#!/usr/bin/env bash
# ONE-TIME: point this monorepo checkout at the in-cluster Gitea instance and
# push it, so ArgoCD (which reads Gitea, not the laptop) has something to
# reconcile from. Safe to re-run (idempotent remote + push).
#
# Credentials embedded in the remote URL land in .git/config in plaintext —
# consistent with this repo's existing lab-only convention of committing fake
# credentials inline (see subprojects/neo4j's NEO4J_AUTH secret). Never do
# this with a real password/remote.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

listen="$(gitops_gitea_http_listen)"
user="$(gitops_gitea_user)"
pw="$(gitops_gitea_password)"
repo="$(gitops_repo_name)"
remote="$(gitops_gitea_remote_name)"

curl -sf -m5 "http://127.0.0.1:${listen}/api/v1/version" >/dev/null \
  || { echo "Gitea not reachable at 127.0.0.1:${listen} — run 'make -C $ROOT/cluster-infra/elbv2 apply' first" >&2; exit 1; }

url="http://${user}:${pw}@127.0.0.1:${listen}/${user}/${repo}.git"

cd "$ROOT"
if git remote get-url "$remote" >/dev/null 2>&1; then
  git remote set-url "$remote" "$url"
else
  git remote add "$remote" "$url"
fi

echo "pushing $(git rev-parse --abbrev-ref HEAD) -> $remote/main (first push auto-creates the repo)..."
git push "$remote" HEAD:main

echo "verifying..."
git ls-remote "$remote" >/dev/null
echo "OK — remote '$remote' pushed."
echo
echo "in-cluster URL for subprojects/neo4j's gitops_repo_url variable:"
echo "  $(gitops_gitea_in_cluster_url)"
