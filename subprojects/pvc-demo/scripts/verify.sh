#!/usr/bin/env bash
# Prove local-path PVC mechanics: bind a PVC, write a marker, delete the pod, and
# read the marker back from the rescheduled pod (data survives a pod restart).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(pvc_ns)"

kubectl apply -f "$HERE/../manifests/demo.yaml" >/dev/null
kubectl -n "$ns" rollout status deploy/keeper --timeout=120s

marker="pvc-demo-$(date -u +%s 2>/dev/null || echo fixed)"
pod() { kubectl -n "$ns" get pod -l app=keeper -o jsonpath='{.items[0].metadata.name}'; }

echo "PVC bound to StorageClass '$(storage_class)':"
kubectl -n "$ns" get pvc "$(pvc_name)" -o wide

kubectl -n "$ns" exec "$(pod)" -- sh -c "echo $marker > /data/marker"
echo "wrote marker: $marker"

kubectl -n "$ns" delete pod -l app=keeper >/dev/null
kubectl -n "$ns" rollout status deploy/keeper --timeout=120s

got="$(kubectl -n "$ns" exec "$(pod)" -- cat /data/marker 2>/dev/null || true)"
echo "read after pod restart: $got"
if [ "$got" = "$marker" ]; then
  echo "OK — local-path PVC data survived the pod restart"
else
  echo "FAIL — marker mismatch" >&2; exit 1
fi
