#!/usr/bin/env bash
# Fast, plain-bash exerciser for scripts/lib.sh, run under kcov by coverage.sh.
# We do NOT run bats under kcov (pathologically slow); this driver touches every
# function and branch so the coverage gate is meaningful. It also self-checks,
# exiting nonzero if any helper drifts.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"

fail() { printf 'ASSERT FAILED: %s\n' "$1" >&2; exit 1; }
eq()   { [ "$1" = "$2" ] || fail "expected '$2', got '$1' ($3)"; }
ok()   { "$@" || fail "expected success: $*"; }
no()   { "$@" && fail "expected failure: $*"; return 0; }

# --- getters: defaults + overrides ------------------------------------------
eq "$(cluster)"      "groundzero"                       "cluster default"
eq "$(CLUSTER_NAME=zed cluster)" "zed"                  "cluster override"
eq "$(aws_region)"   "us-east-1"                         "region default"
eq "$(AWS_DEFAULT_REGION=eu-west-1 aws_region)" "eu-west-1" "region override"
eq "$(aws_account)"  "000000000000"                      "account default"
eq "$(AWS_ACCOUNT_ID=123456789012 aws_account)" "123456789012" "account override"
eq "$(floci_endpoint)" "http://127.0.0.1:4566"          "endpoint default"
eq "$(AWS_ENDPOINT_URL=http://x:1 floci_endpoint)" "http://x:1" "endpoint override"
eq "$(floci_container)" "floci"                          "container default"
eq "$(FLOCI_CONTAINER=fc floci_container)" "fc"          "container override"
eq "$(floci_port)"   "4566"                              "port default"
eq "$(FLOCI_PORT=9999 floci_port)" "9999"                "port override"

eq "$(kube_context)" "arn:aws:eks:us-east-1:000000000000:cluster/groundzero" "kube_context"
eq "$(CLUSTER_NAME=zed kube_context)" "arn:aws:eks:us-east-1:000000000000:cluster/zed" "kube_context override"
eq "$(eks_container)" "floci-eks-groundzero"             "eks_container"
eq "$(CLUSTER_NAME=zed eks_container)" "floci-eks-zed"   "eks_container override"
eq "$(ecr_container)" "floci-ecr-registry"               "ecr_container default"
eq "$(ECR_CONTAINER=r ecr_container)" "r"                "ecr_container override"
eq "$(ecr_port)" "5100"                                  "ecr_port default"
eq "$(ECR_PORT=5200 ecr_port)" "5200"                    "ecr_port override"
eq "$(ecr_registry_host)" "000000000000.dkr.ecr.us-east-1.localhost.floci.io:5100" "ecr_registry_host"

# --- have_cmd / require_cmds ------------------------------------------------
ok have_cmd sh
no have_cmd this-command-does-not-exist-xyz
ok require_cmds sh
no require_cmds sh this-command-does-not-exist-xyz 2>/dev/null
# direct call so kcov attributes the missing-command branch (lines in require_cmds)
require_cmds this-command-does-not-exist-xyz >/dev/null 2>&1 || true

# --- is_valid_port ----------------------------------------------------------
ok is_valid_port 1
ok is_valid_port 4566
ok is_valid_port 65535
no is_valid_port 0
no is_valid_port 65536
no is_valid_port abc
no is_valid_port ''

# --- is_safe_bind (the policy gate) -----------------------------------------
ok is_safe_bind 127.0.0.1
ok is_safe_bind 192.168.135.2
ok is_safe_bind ::1
no is_safe_bind ''
no is_safe_bind 0.0.0.0
no is_safe_bind '*'
no is_safe_bind '::'
no is_safe_bind '[::]'
no is_safe_bind '0:0:0:0:0:0:0:0'

# --- port_bind_hosts --------------------------------------------------------
eq "$(printf '0.0.0.0:4566->4566/tcp, [::]:4566->4566/tcp' | port_bind_hosts | paste -sd, -)" \
   "0.0.0.0,[::]" "port_bind_hosts published pair"
eq "$(printf '127.0.0.1:5100->5000/tcp' | port_bind_hosts)" "127.0.0.1" "port_bind_hosts loopback"
eq "$(printf '6443/tcp' | port_bind_hosts)" "" "port_bind_hosts unpublished skipped"

# --- lsof_bind_hosts --------------------------------------------------------
LSOF_SAMPLE='COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME
ssh 1 u 3u IPv4 0 0t0 TCP *:4566 (LISTEN)
docker 2 u 4u IPv4 0 0t0 TCP 127.0.0.1:5100 (LISTEN)'
eq "$(printf '%s\n' "$LSOF_SAMPLE" | lsof_bind_hosts | paste -sd, -)" "*,127.0.0.1" "lsof_bind_hosts"

# --- is_lab_container -------------------------------------------------------
ok is_lab_container floci
ok is_lab_container floci-eks-groundzero
ok is_lab_container floci-ecr-registry
no is_lab_container neo4j
no is_lab_container some-other-container

echo "lib.sh exercised OK"
