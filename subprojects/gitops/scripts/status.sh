#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

echo "== gitea ($(go_git_ns)) =="
kubectl -n "$(go_git_ns)" get pods,svc,pvc -o wide 2>/dev/null || true
echo
echo "== argocd ($(go_argocd_ns)) =="
kubectl -n "$(go_argocd_ns)" get pods,svc -o wide 2>/dev/null || true
echo
echo "== argocd Applications (all namespaces they target) =="
kubectl -n "$(go_argocd_ns)" get application -o wide 2>/dev/null || true
