#!/usr/bin/env bash
# Remove the 3 core releases but KEEP their data: `helm uninstall` deletes the
# StatefulSets/Services, but each core's `data` (and `backups`) PVC is
# retained (the chart's default persistentVolumeClaimRetentionPolicy is
# Kubernetes' own default, Retain) — so `down && up` preserves the graph.
# Use `make destroy` to wipe data too.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(ne_ns)"

while IFS= read -r s; do
  helm uninstall "$s" --namespace "$ns" --ignore-not-found >/dev/null 2>&1 || true
done <<<"$(ne_servers)"

echo "neo4j enterprise workload removed; data/backups PVCs preserved in namespace '$ns'"
echo "(run 'make destroy' to delete the namespace and its data)"
