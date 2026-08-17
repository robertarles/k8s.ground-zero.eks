#!/usr/bin/env bash
# Print the ArgoCD UI URL(s) + admin login. No browser, no port-forward --
# just the info, for when you already know where you're pointing a browser
# and just need the password.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

pw="$(kubectl -n "$(gitops_argocd_ns)" get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)"

echo "ArgoCD UI (persistent, via ALB): http://127.0.0.1:$(gitops_argocd_http_listen)/  (needs 'make expose' to have run at least once)"
echo "ArgoCD UI (foreground port-forward): 'make forward', then http://127.0.0.1:8085/"
echo "login: admin / ${pw:-<argocd-initial-admin-secret not found — was it rotated/deleted?>}"
