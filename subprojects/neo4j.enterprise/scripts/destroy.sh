#!/usr/bin/env bash
# Delete the namespace and therefore its data/backups PVCs (irreversible).
# Use `make backup` first if you want the data to survive this.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(ne_ns)"

while IFS= read -r s; do
  helm uninstall "$s" --namespace "$ns" --ignore-not-found >/dev/null 2>&1 || true
done <<<"$(ne_servers)"
kubectl delete namespace "$ns" --ignore-not-found
