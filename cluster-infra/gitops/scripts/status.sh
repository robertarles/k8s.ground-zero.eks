#!/usr/bin/env bash
# Health only -- no credentials here, safe to run in a loop. See scripts/info.sh
# for URLs+credentials / CLI usage (this repo's status/info split).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

echo "== readiness =="
argocd_url="http://127.0.0.1:$(gitops_argocd_http_listen)/"
if curl -sf -o /dev/null -m3 "$argocd_url"; then
  echo "ArgoCD UI: ready — $argocd_url  (login: 'make info')"
else
  echo "ArgoCD UI: not reachable yet (needs 'make up' + 'make expose')"
fi
if curl -sf -o /dev/null -m3 "http://127.0.0.1:$(gitops_gitea_http_listen)/api/v1/version"; then
  echo "Gitea: ready  (CLI usage: 'make info')"
else
  echo "Gitea: not reachable yet (needs 'make up' + 'make expose')"
fi
echo

echo "== gitea ($(gitops_git_ns)) =="
kubectl -n "$(gitops_git_ns)" get pods,svc,pvc -o wide 2>/dev/null || true
echo
echo "== argocd ($(gitops_argocd_ns)) =="
kubectl -n "$(gitops_argocd_ns)" get pods,svc -o wide 2>/dev/null || true
echo
echo "== argocd Applications (all namespaces they target) =="
kubectl -n "$(gitops_argocd_ns)" get application -o wide 2>/dev/null || true
