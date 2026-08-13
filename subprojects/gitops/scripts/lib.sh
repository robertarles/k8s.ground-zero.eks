#!/usr/bin/env bash
# Pure-ish helpers for the gitops subproject. Reuses the repo-root lib.
# Defaults here must stay in sync with variables.tf's defaults — same
# duplication-by-convention already used between cluster/variables.tf and
# scripts/lib.sh's cluster() default, and between neo4j.declarative's
# variables.tf and its own nd_* helpers.
_GO_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_GO_LIB_DIR/../../../scripts/lib.sh"

go_argocd_ns()      { printf '%s' "${GO_ARGOCD_NS:-argocd}"; }
go_git_ns()         { printf '%s' "${GO_GIT_NS:-git-server}"; }
go_gitea_user()     { printf '%s' "${GO_GITEA_USER:-gitops}"; }
go_gitea_password() { printf '%s' "${GO_GITEA_PASSWORD:-labpassword}"; }
go_gitea_http_listen() { printf '%s' "${GO_GITEA_HTTP_LISTEN:-8084}"; }
# The repo Gitea mirrors — this monorepo, pushed whole (see bootstrap-repo.sh).
go_repo_name()      { printf '%s' "${GO_REPO_NAME:-k8s.ground-zero.eks}"; }
go_gitea_remote_name() { printf '%s' "gitops"; }

# In-cluster URL ArgoCD's repo-server reaches Gitea at.
go_gitea_in_cluster_url() {
  printf 'http://gitea-http.%s.svc.cluster.local:3000/%s/%s.git' "$(go_git_ns)" "$(go_gitea_user)" "$(go_repo_name)"
}

# Host-side URL (through the elbv2 ALB) a laptop `git push`/`git clone` uses.
go_gitea_host_url() {
  printf 'http://127.0.0.1:%s/%s/%s.git' "$(go_gitea_http_listen)" "$(go_gitea_user)" "$(go_repo_name)"
}
