#!/usr/bin/env bats
# Unit tests for the gitops pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset GITOPS_ARGOCD_NS GITOPS_GIT_NS GITOPS_GITEA_USER GITOPS_GITEA_PASSWORD GITOPS_GITEA_HTTP_LISTEN GITOPS_ARGOCD_HTTP_LISTEN GITOPS_REPO_NAME
  source "$SUBP/scripts/lib.sh"
}

@test "defaults" {
  [ "$(gitops_argocd_ns)" = "argocd" ]
  [ "$(gitops_git_ns)" = "git-server" ]
  [ "$(gitops_gitea_user)" = "gitops" ]
  [ "$(gitops_gitea_password)" = "labpassword" ]
  [ "$(gitops_gitea_http_listen)" = "8084" ]
  [ "$(gitops_argocd_http_listen)" = "8086" ]
  [ "$(gitops_repo_name)" = "k8s.ground-zero.eks" ]
  [ "$(gitops_gitea_remote_name)" = "gitops" ]
}

@test "http listen ports are inside the elb loopback range" {
  source "$SUBP/../elbv2/scripts/lib.sh"
  run listener_port_in_range "$(gitops_gitea_http_listen)"
  [ "$status" -eq 0 ]
  run listener_port_in_range "$(gitops_argocd_http_listen)"
  [ "$status" -eq 0 ]
}

@test "in-cluster and host URLs are well-formed" {
  [ "$(gitops_gitea_in_cluster_url)" = "http://gitea-http.git-server.svc.cluster.local:3000/gitops/k8s.ground-zero.eks.git" ]
  [ "$(gitops_gitea_host_url)" = "http://127.0.0.1:8084/gitops/k8s.ground-zero.eks.git" ]
}

@test "overrides" {
  run bash -c 'export GITOPS_ARGOCD_NS=x GITOPS_GIT_NS=y; source "'"$SUBP"'/scripts/lib.sh"; echo "$(gitops_argocd_ns):$(gitops_git_ns)"'
  [ "$output" = "x:y" ]
}

@test "argocd http listen override" {
  run bash -c 'export GITOPS_ARGOCD_HTTP_LISTEN=8098; source "'"$SUBP"'/scripts/lib.sh"; gitops_argocd_http_listen'
  [ "$output" = "8098" ]
}
