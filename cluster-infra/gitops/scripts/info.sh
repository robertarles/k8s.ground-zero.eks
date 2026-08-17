#!/usr/bin/env bash
# Print the ArgoCD UI URL(s) + admin login. No browser, no port-forward --
# just the info, for when you already know where you're pointing a browser
# and just need the password. This is the 'info' half of this repo's
# status/info split: 'status' is health only (safe to run in a loop), 'info'
# is connection details (URLs/ports/credentials), so secrets don't get
# re-printed on every routine health check.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

pw="$(kubectl -n "$(gitops_argocd_ns)" get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)"

echo "ArgoCD UI (persistent, via ALB): http://127.0.0.1:$(gitops_argocd_http_listen)/  (needs 'make expose' to have run at least once)"
echo "ArgoCD UI (foreground port-forward): 'make forward', then http://127.0.0.1:8085/"
echo "login: admin / ${pw:-<argocd-initial-admin-secret not found — was it rotated/deleted?>}"

echo
remote="$(gitops_gitea_remote_name)"
if git -C "$ROOT" remote get-url "$remote" >/dev/null 2>&1; then
  echo "Gitea: remote '$remote' already configured in this checkout (credentials embedded in .git/config):"
  echo "  git push $remote main"
  echo "  git pull $remote main"
else
  echo "Gitea: remote not yet configured in this checkout."
  echo "  One-time setup: make bootstrap-repo"
  echo "  Or clone directly: git clone http://$(gitops_gitea_user):$(gitops_gitea_password)@127.0.0.1:$(gitops_gitea_http_listen)/$(gitops_gitea_user)/$(gitops_repo_name).git"
fi
