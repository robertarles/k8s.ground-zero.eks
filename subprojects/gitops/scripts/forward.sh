#!/usr/bin/env bash
# Port-forward the ArgoCD UI/API (foreground). Prints the initial admin
# password (auto-created by argocd-server on first boot in
# argocd-initial-admin-secret) alongside the forward, same convention as
# neo4j.enterprise/README stating default lab credentials plainly.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(go_argocd_ns)"

kubectl -n "$ns" rollout status deploy/argocd-server --timeout=180s

pw="$(kubectl -n "$ns" get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)"
echo "ArgoCD UI: http://127.0.0.1:8085 (plain HTTP — configs.params.server.insecure=true, no ingress/cert story in this lab)"
echo "login: admin / ${pw:-<argocd-initial-admin-secret not found yet>}"

while true; do
  kubectl -n "$ns" port-forward --address 127.0.0.1 svc/argocd-server 8085:80 || true
  echo "port-forward exited; retrying..."; sleep 2
done
