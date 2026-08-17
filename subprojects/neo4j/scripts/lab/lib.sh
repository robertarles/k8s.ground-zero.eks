#!/usr/bin/env bash
# Helpers for the neo4j subproject's lab-only operational tooling
# (scripts/lab/*.sh). This used to be split across a top-level scripts/lib.sh
# ("portable" config mirrors) plus lab-only additions here, but every real
# consumer of the top-level file was itself lab-only (or a unit test) --
# nothing in a final deployment ever executes any bash from this repo, since
# ArgoCD reconciles values/*.yaml + servers.yaml directly. So it collapsed
# into one file — see k8s.ground-zero.eks-6btr.
#
# nd_ns/nd_cluster/nd_password/nd_secret/nd_chart_version/nd_servers/nd_seed
# must stay in sync with variables.tf's defaults — the same
# duplication-by-convention already used between cluster/variables.tf and
# this repo's root scripts/lib.sh's cluster() default. nd_http_listen/
# nd_backup_dir are Floci-specific (ALB port, host backup path) and have no
# Terraform equivalent to mirror.
_ND_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../scripts/lib.sh
source "$_ND_LIB_DIR/../../../../scripts/lib.sh"

nd_ns()            { printf '%s' "${ND_NS:-neo4j-heimdall}"; }
nd_cluster()       { printf '%s' "${ND_CLUSTER_NAME:-neo4j-heimdall}"; }
nd_password()      { printf '%s' "${NEO4J_PASSWORD:-labpassword}"; }
nd_secret()        { printf '%s' "neo4j-heimdall-auth"; }
nd_chart_version() { printf '%s' "${ND_CHART_VERSION:-2026.7.1}"; }
# Raft topology, one ArgoCD-reconciled Helm release per entry -- read from
# servers.yaml (the git-watched source of truth for ArgoCD's ApplicationSet,
# see manifests/applicationset.yaml.tftpl), not hardcoded here, so these
# scripts stay correct as servers.yaml is edited.
nd_servers() { sed -n 's/^- server: *//p' "$_ND_LIB_DIR/../../servers.yaml"; }
nd_seed()    { nd_servers | head -1; }

# HTTP browser listener on the ALB (must be inside the loopback-published
# range). Lab-only: a real dev/prod EKS deployment has a real Ingress/ALB
# Controller, not Floci's emulated elbv2 stack.
nd_http_listen() { printf '%s' "${ND_HTTP_LISTEN:-8083}"; }

# Host-side backup destination — survives `make destroy` (namespace
# deletion), which the in-cluster `backups` PVC does not. Lab-only: this
# laptop-driven, host-filesystem backup flow is not how a real prod
# deployment does backup/recovery — see k8s.ground-zero.eks-4e90, which
# scopes that as a documented runbook (likely an in-cluster CronJob + real
# object storage), not a portable script.
nd_backup_dir() { printf '%s' "${ND_BACKUP_DIR:-$HOME/.local/share/floci-eks/neo4j-heimdall-backups}"; }
