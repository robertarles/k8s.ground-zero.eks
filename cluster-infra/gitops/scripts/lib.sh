#!/usr/bin/env bash
# Pure-ish helpers for the gitops subproject. Reuses the repo-root lib.
# Defaults here must stay in sync with variables.tf's defaults — same
# duplication-by-convention already used between cluster/variables.tf and
# scripts/lib.sh's cluster() default, and between subprojects/neo4j's
# variables.tf and its own nd_* helpers.
_GITOPS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_GITOPS_LIB_DIR/../../../scripts/lib.sh"

gitops_argocd_ns()      { printf '%s' "${GITOPS_ARGOCD_NS:-argocd}"; }
gitops_git_ns()         { printf '%s' "${GITOPS_GIT_NS:-git-server}"; }
gitops_gitea_user()     { printf '%s' "${GITOPS_GITEA_USER:-gitops}"; }
gitops_gitea_password() { printf '%s' "${GITOPS_GITEA_PASSWORD:-labpassword}"; }
gitops_gitea_http_listen() { printf '%s' "${GITOPS_GITEA_HTTP_LISTEN:-8084}"; }
gitops_argocd_http_listen() { printf '%s' "${GITOPS_ARGOCD_HTTP_LISTEN:-8086}"; }
# The repo Gitea mirrors — this monorepo, pushed whole (see bootstrap-repo.sh).
gitops_repo_name()      { printf '%s' "${GITOPS_REPO_NAME:-k8s.ground-zero.eks}"; }
gitops_gitea_remote_name() { printf '%s' "gitops"; }

# In-cluster URL ArgoCD's repo-server reaches Gitea at.
gitops_gitea_in_cluster_url() {
  printf 'http://gitea-http.%s.svc.cluster.local:3000/%s/%s.git' "$(gitops_git_ns)" "$(gitops_gitea_user)" "$(gitops_repo_name)"
}

# Host-side URL (through the elbv2 ALB) a laptop `git push`/`git clone` uses.
gitops_gitea_host_url() {
  printf 'http://127.0.0.1:%s/%s/%s.git' "$(gitops_gitea_http_listen)" "$(gitops_gitea_user)" "$(gitops_repo_name)"
}
