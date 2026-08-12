#!/usr/bin/env bash
# Deploy the 3-core Neo4j Enterprise causal cluster via the official Neo4j
# Helm charts (idempotent). Each core is its own `helm upgrade --install`
# release sharing neo4j.name — discovery is Kubernetes-native (each core's
# RBAC lets it list its peers by label), so there is no static
# discovery-member list to keep in sync across the 3 releases.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
SUB="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(ne_ns)"; cluster="$(ne_cluster)"

require_cmds helm kubectl || exit 1
kubectl get nodes >/dev/null 2>&1 || { echo "cluster not up — run 'make -C $ROOT cluster-up'" >&2; exit 1; }
kubectl get storageclass local-path >/dev/null 2>&1 || { echo "local-path StorageClass missing" >&2; exit 1; }

kubectl apply -f "$SUB/manifests/namespace.yaml" >/dev/null
kubectl apply -f "$SUB/manifests/secret.yaml" >/dev/null

helm repo add neo4j https://helm.neo4j.com/neo4j >/dev/null 2>&1 || true
helm repo update neo4j >/dev/null

# Install/upgrade all 3 releases first (no --wait): with minimumClusterSize=3
# no single core reports ready until all 3 exist and have found each other,
# so waiting release-by-release would just time out on server-1 alone.
while IFS= read -r s; do
  echo "applying release '$s' (first run pulls the enterprise image)..."
  helm upgrade --install "$s" neo4j/neo4j \
    --version "$(ne_chart_version)" \
    --namespace "$ns" \
    -f "$SUB/values/base.yaml" \
    -f "$SUB/values/lab.yaml" \
    --set neo4j.name="$cluster" \
    --timeout 10m
done <<<"$(ne_servers)"

echo "waiting for all 3 cores to become Ready (raft formation)..."
while IFS= read -r s; do
  kubectl -n "$ns" rollout status statefulset/"$s" --timeout=600s
done <<<"$(ne_servers)"

echo "neo4j enterprise cluster '$cluster' up (3/3 cores)."
echo "expose the HTTP browser via the ALB: 'make expose'  (Bolt: 'make forward')"
