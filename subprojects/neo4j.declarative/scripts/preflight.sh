#!/usr/bin/env bash
# Guard rails 'terraform apply' can't give as clear an error for: reuses the
# same checks neo4j.enterprise/scripts/up.sh ran before its helm loop.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
# shellcheck source=lib.sh
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

require_cmds terraform kubectl || exit 1
kubectl get nodes >/dev/null 2>&1 || { echo "cluster not up — run 'make -C $ROOT cluster-up'" >&2; exit 1; }
kubectl get storageclass local-path >/dev/null 2>&1 || { echo "local-path StorageClass missing" >&2; exit 1; }
kubectl get crd applications.argoproj.io >/dev/null 2>&1 || { echo "ArgoCD not installed — run 'make -C $ROOT/subprojects/gitops up' first" >&2; exit 1; }
