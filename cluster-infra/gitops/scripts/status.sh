#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

echo "== gitea ($(gitops_git_ns)) =="
kubectl -n "$(gitops_git_ns)" get pods,svc,pvc -o wide 2>/dev/null || true
echo
echo "== argocd ($(gitops_argocd_ns)) =="
kubectl -n "$(gitops_argocd_ns)" get pods,svc -o wide 2>/dev/null || true
echo
echo "== argocd Applications (all namespaces they target) =="
kubectl -n "$(gitops_argocd_ns)" get application -o wide 2>/dev/null || true
