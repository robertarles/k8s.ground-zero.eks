#!/usr/bin/env bash
# Portable-ish config mirrors for the neo4j subproject — mirror variables.tf's
# defaults for shell use, with no Floci-specific literals (paths, ports,
# sibling-subproject assumptions). These are the values a real dev/prod
# deployment's own tooling would define equivalents of, not code it imports.
# Reuses the repo-root lib. Must stay in sync with variables.tf's defaults —
# the same duplication-by-convention already used between cluster/variables.tf
# and this repo's root scripts/lib.sh's cluster() default.
#
# Lab-only additions (ALB listen port, host-side backup path) live in
# scripts/lab/lib.sh, layered on top of this file — see k8s.ground-zero.eks-6btr.
_ND_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_ND_LIB_DIR/../../../scripts/lib.sh"

nd_ns()            { printf '%s' "${ND_NS:-neo4j-heimdall}"; }
nd_cluster()       { printf '%s' "${ND_CLUSTER_NAME:-neo4j-heimdall}"; }
nd_password()      { printf '%s' "${NEO4J_PASSWORD:-labpassword}"; }
nd_secret()        { printf '%s' "neo4j-heimdall-auth"; }
nd_chart_version() { printf '%s' "${ND_CHART_VERSION:-2026.7.1}"; }
# Raft topology, one ArgoCD-reconciled Helm release per entry -- read from
# servers.yaml (the git-watched source of truth for ArgoCD's ApplicationSet,
# see manifests/applicationset.yaml.tftpl), not hardcoded here, so these
# scripts stay correct as servers.yaml is edited.
nd_servers() { sed -n 's/^- server: *//p' "$_ND_LIB_DIR/../servers.yaml"; }
nd_seed()    { nd_servers | head -1; }
