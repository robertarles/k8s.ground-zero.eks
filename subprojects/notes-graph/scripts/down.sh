#!/usr/bin/env bash
# Remove neo4j's workload but KEEP its data: delete the StatefulSet, Service and
# Secret, but leave the namespace and the PVC (data-neo4j-0) intact, so
# `down && up` preserves the graph. Use `make destroy` to wipe data too.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(ng_ns)"

kubectl -n "$ns" delete statefulset neo4j --ignore-not-found >/dev/null 2>&1 || true
kubectl -n "$ns" delete service neo4j --ignore-not-found >/dev/null 2>&1 || true
kubectl -n "$ns" delete secret neo4j-auth --ignore-not-found >/dev/null 2>&1 || true
echo "neo4j workload removed; PVC data-neo4j-0 preserved in namespace '$ns'"
echo "(run 'make destroy' to delete the namespace and its data)"
