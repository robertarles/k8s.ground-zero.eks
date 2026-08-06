#!/usr/bin/env bash
# Deploy neo4j (idempotent). Data persists in the StatefulSet's local-path PVC.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(ng_ns)"

kubectl get nodes >/dev/null 2>&1 || { echo "cluster not up — run 'make -C $ROOT cluster-up'" >&2; exit 1; }
kubectl get storageclass local-path >/dev/null 2>&1 || { echo "local-path StorageClass missing" >&2; exit 1; }

kubectl apply -f "$HERE/../manifests/namespace.yaml" >/dev/null
kubectl apply -f "$HERE/../manifests/secret.yaml" >/dev/null
kubectl apply -f "$HERE/../manifests/service.yaml" >/dev/null
kubectl apply -f "$HERE/../manifests/statefulset.yaml" >/dev/null

echo "waiting for neo4j to become ready (first run pulls the image)..."
kubectl -n "$ns" rollout status statefulset/neo4j --timeout=600s
echo "neo4j ready."
echo "expose the HTTP browser via the ALB: 'make expose'  (Bolt: 'make forward')"
