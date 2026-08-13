#!/usr/bin/env bats
# Unit tests for the gitops pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset GO_ARGOCD_NS GO_GIT_NS GO_GITEA_USER GO_GITEA_PASSWORD GO_GITEA_HTTP_LISTEN GO_REPO_NAME
  source "$SUBP/scripts/lib.sh"
}

@test "defaults" {
  [ "$(go_argocd_ns)" = "argocd" ]
  [ "$(go_git_ns)" = "git-server" ]
  [ "$(go_gitea_user)" = "gitops" ]
  [ "$(go_gitea_password)" = "labpassword" ]
  [ "$(go_gitea_http_listen)" = "8084" ]
  [ "$(go_repo_name)" = "k8s.ground-zero.eks" ]
  [ "$(go_gitea_remote_name)" = "gitops" ]
}

@test "http listen is inside the elb loopback range" {
  source "$SUBP/../elbv2/scripts/lib.sh"
  run listener_port_in_range "$(go_gitea_http_listen)"
  [ "$status" -eq 0 ]
}

@test "in-cluster and host URLs are well-formed" {
  [ "$(go_gitea_in_cluster_url)" = "http://gitea-http.git-server.svc.cluster.local:3000/gitops/k8s.ground-zero.eks.git" ]
  [ "$(go_gitea_host_url)" = "http://127.0.0.1:8084/gitops/k8s.ground-zero.eks.git" ]
}

@test "overrides" {
  run bash -c 'export GO_ARGOCD_NS=x GO_GIT_NS=y; source "'"$SUBP"'/scripts/lib.sh"; echo "$(go_argocd_ns):$(go_git_ns)"'
  [ "$output" = "x:y" ]
}
