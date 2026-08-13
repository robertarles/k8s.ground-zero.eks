#!/usr/bin/env bash
# Pure-ish helpers for the neo4j.declarative subproject. Reuses the repo-root
# lib. Mirrors neo4j.enterprise/scripts/lib.sh's ne_* helpers (nd_* here) —
# these values must stay in sync with the Terraform defaults in variables.tf,
# the same duplication-by-convention already used between cluster/variables.tf
# and scripts/lib.sh's cluster() default.
_ND_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_ND_LIB_DIR/../../../scripts/lib.sh"

nd_ns()            { printf '%s' "${ND_NS:-neo4j-declarative}"; }
nd_cluster()       { printf '%s' "${ND_CLUSTER_NAME:-declarative-cluster}"; }
nd_password()      { printf '%s' "${NEO4J_PASSWORD:-labpassword}"; }
nd_secret()        { printf '%s' "neo4j-declarative-auth"; }
nd_chart_version() { printf '%s' "${ND_CHART_VERSION:-2026.7.1}"; }
# The 3 raft cores, one Helm release each (via helm_release, not the CLI).
nd_servers() { printf 'server-1\nserver-2\nserver-3'; }
nd_seed()    { printf '%s' "server-1"; }
# HTTP browser listener on the ALB (must be inside the loopback-published range).
nd_http_listen() { printf '%s' "${ND_HTTP_LISTEN:-8083}"; }
# Host-side backup destination — survives `make destroy` (namespace deletion),
# which the in-cluster `backups` PVC does not.
nd_backup_dir() { printf '%s' "${ND_BACKUP_DIR:-$HOME/.local/share/floci-eks/neo4j-declarative-backups}"; }
