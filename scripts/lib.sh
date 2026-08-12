#!/usr/bin/env bash
# Shared pure helpers for the Floci-EKS laboratory scripts.
#
# Everything here is side-effect free (string/predicate/parse helpers) so it can
# be unit-tested under kcov without a live cluster or a running Floci. Values are
# overridable via env, resolved at call time.
#
# Substrate note: this lab runs on Floci (a local AWS emulator) over Docker,
# which on this machine is provided by Colima. There is no Podman here — the
# sibling kind lab used Podman; this one does not.

# --- identity / endpoints ----------------------------------------------------

cluster()      { printf '%s' "${CLUSTER_NAME:-groundzero}"; }
aws_region()   { printf '%s' "${AWS_DEFAULT_REGION:-us-east-1}"; }
aws_account()  { printf '%s' "${AWS_ACCOUNT_ID:-000000000000}"; }

# Floci is published loopback-only; the endpoint the AWS CLI/Terraform talk to.
floci_endpoint()  { printf '%s' "${AWS_ENDPOINT_URL:-http://127.0.0.1:4566}"; }
floci_container() { printf '%s' "${FLOCI_CONTAINER:-floci}"; }
floci_port()      { printf '%s' "${FLOCI_PORT:-4566}"; }

# Name of the local AWS CLI profile carrying Floci's fake creds + endpoint
# (see aws-profile.sh). Baked into the kubeconfig's exec plugin args by
# kubeconfig.sh so token generation is self-contained — no ambient env vars
# needed, which is what makes it work for non-shell consumers (GUI apps,
# menubar clients, cron) and not just an `eval "$(make aws-env)"` terminal.
aws_profile_name() { printf '%s' "${AWS_PROFILE_NAME:-groundzero}"; }

# The kubectl context that `aws eks update-kubeconfig` creates: the cluster ARN.
kube_context() {
  printf 'arn:aws:eks:%s:%s:cluster/%s' "$(aws_region)" "$(aws_account)" "$(cluster)"
}

# Docker container names Floci derives from a cluster/registry name.
eks_container() { printf 'floci-eks-%s' "$(cluster)"; }
ecr_container() { printf '%s' "${ECR_CONTAINER:-floci-ecr-registry}"; }

# ECR registry host as Floci returns it in repositoryUri, e.g.
# 000000000000.dkr.ecr.us-east-1.localhost:5100. The `.localhost` TLD resolves to
# loopback; the in-cluster containerd mirror maps this host to the registry.
ecr_port()          { printf '%s' "${ECR_PORT:-5100}"; }
ecr_registry_host() {
  printf '%s.dkr.ecr.%s.localhost:%s' "$(aws_account)" "$(aws_region)" "$(ecr_port)"
}

# --- command presence --------------------------------------------------------

# True if a command exists on PATH.
have_cmd() { command -v "$1" >/dev/null 2>&1; }

# Ensure every named command is present; prints the missing ones to stderr.
require_cmds() {
  local missing=0 c
  for c in "$@"; do
    have_cmd "$c" || { printf 'missing required command: %s\n' "$c" >&2; missing=1; }
  done
  return "$missing"
}

# --- validation --------------------------------------------------------------

# True for an integer in the valid TCP port range.
is_valid_port() {
  case "$1" in
    '' | *[!0-9]*) return 1 ;;
  esac
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

# --- network exposure policy (SAFETY — default deny) -------------------------
# The laptop joins untrusted Wi-Fi. Any host-published port MUST bind a specific
# address (loopback or a known private IP), NEVER all-interfaces. Tooling fails
# closed: an empty/all-interfaces bind is unsafe. This is the single most
# important predicate in the repo — Floci itself violates the policy (it
# publishes 0.0.0.0), so the audit built on this runs fail-closed against a
# dependency that ignores it.
is_safe_bind() {
  case "$1" in
    '' | '0.0.0.0' | '*' | '::' | '[::]' | '0:0:0:0:0:0:0:0') return 1 ;;
    *) return 0 ;;
  esac
}

# --- port-mapping parsing (feeds the exposure audit) -------------------------

# Read `docker ... --format '{{.Ports}}'` field(s) on stdin and print the host
# bind address of every PUBLISHED mapping (tokens containing '->'), one per line.
# Exposed-but-unpublished ports (e.g. "6443/tcp", no '->') are skipped.
#   0.0.0.0:4566->4566/tcp   -> 0.0.0.0
#   127.0.0.1:5100->5000/tcp -> 127.0.0.1
#   [::]:4566->4566/tcp      -> [::]
port_bind_hosts() {
  tr ',' '\n' \
    | grep -F -e '->' \
    | sed -E 's/->.*//; s/:[0-9]+$//; s/^[[:space:]]+//; s/[[:space:]]+$//' \
    | grep -v -e '^$'
}

# Read `lsof -nP -iTCP -sTCP:LISTEN` output on stdin and print the bind address
# of every LISTEN socket (the part of the NAME column before the final ':port').
#   *:4566          -> *
#   127.0.0.1:4566  -> 127.0.0.1
#   [::1]:4566      -> [::1]
lsof_bind_hosts() {
  awk 'NR>1 {print $(NF-1)}' \
    | sed -E 's/:[0-9]+$//' \
    | grep -v -e '^$'
}

# True if a container name belongs to this lab (Floci-owned). Floci names its
# children `floci`, `floci-eks-*`, `floci-ecr-*`, etc. — all `floci`-prefixed.
is_lab_container() {
  case "$1" in
    floci | floci-*) return 0 ;;
    *) return 1 ;;
  esac
}
