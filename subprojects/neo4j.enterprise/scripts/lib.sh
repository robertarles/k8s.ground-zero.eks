#!/usr/bin/env bash
# Pure-ish helpers for the neo4j.enterprise subproject. Reuses the repo-root lib.
_NE_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_NE_LIB_DIR/../../../scripts/lib.sh"

ne_ns()       { printf '%s' "${NE_NS:-neo4j-enterprise}"; }
ne_cluster()  { printf '%s' "${NE_CLUSTER_NAME:-lab-cluster}"; }
ne_password() { printf '%s' "${NEO4J_PASSWORD:-labpassword}"; }
ne_secret()   { printf '%s' "neo4j-enterprise-auth"; }
# Pinned chart version — bump deliberately, matching this repo's pin-everything
# convention (see cluster/floci.env's k3s pin).
ne_chart_version() { printf '%s' "${NE_CHART_VERSION:-2026.7.1}"; }
# The 3 raft cores, one Helm release each.
ne_servers() { printf 'server-1\nserver-2\nserver-3'; }
ne_seed()    { printf '%s' "server-1"; }
# HTTP browser listener on the ALB (must be inside the loopback-published range).
ne_http_listen() { printf '%s' "${NE_HTTP_LISTEN:-8082}"; }
# Host-side backup destination — survives `make destroy` (namespace deletion),
# which the in-cluster `backups` PVC does not.
ne_backup_dir() { printf '%s' "${NE_BACKUP_DIR:-$HOME/.local/share/floci-eks/neo4j-enterprise-backups}"; }
