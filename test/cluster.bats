#!/usr/bin/env bats
# Live smoke tests. Run against a cluster that is already up:
#   make cluster-up ALLOW_EXPOSED=1 && make test
# Bind-safety is a first-class citizen here, not an afterthought.

setup_file() {
  export REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  set -a; . "$REPO/cluster/floci.env"; set +a
  export AWS_ENDPOINT_URL="http://${FLOCI_BIND:-127.0.0.1}:${FLOCI_PORT:-4566}"
  export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
  export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
  export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
  export KUBECONFIG="$REPO/.kube/config"
}

cluster_up() { kubectl get nodes >/dev/null 2>&1; }

@test "cluster is reachable" {
  cluster_up || skip "no cluster (run 'make cluster-up')"
  run kubectl cluster-info
  [ "$status" -eq 0 ]
}

@test "a control-plane node is Ready" {
  cluster_up || skip "no cluster"
  run kubectl get nodes --no-headers
  [ "$status" -eq 0 ]
  [[ "$output" == *"control-plane"* ]]
  [[ "$output" == *"Ready"* ]]
}

@test "a pod schedules and runs" {
  cluster_up || skip "no cluster"
  kubectl delete pod smoke-pause --ignore-not-found >/dev/null 2>&1
  kubectl run smoke-pause --image=busybox:1.36 --restart=Never --command -- sleep 300
  run kubectl wait --for=condition=Ready pod/smoke-pause --timeout=90s
  kubectl delete pod smoke-pause --ignore-not-found >/dev/null 2>&1
  [ "$status" -eq 0 ]
}

@test "ECR round-trip: host push is pulled in-cluster, digest matching" {
  cluster_up || skip "no cluster"
  command -v docker >/dev/null || skip "docker missing"
  local repo=smoke reg=localhost:${ECR_PORT:-5100} host
  host="$(cd "$REPO" && source scripts/lib.sh && ecr_registry_host)"
  aws ecr describe-repositories --repository-names "$repo" >/dev/null 2>&1 \
    || aws ecr create-repository --repository-name "$repo" >/dev/null
  docker pull busybox:1.36 >/dev/null 2>&1 || true
  docker tag busybox:1.36 "$reg/$repo:t" >/dev/null
  local pushed
  pushed="$(docker push "$reg/$repo:t" 2>&1 | sed -nE 's/.*digest: (sha256:[0-9a-f]+).*/\1/p' | head -1)"
  [ -n "$pushed" ]
  kubectl delete pod smoke-ecr --ignore-not-found >/dev/null 2>&1
  kubectl run smoke-ecr --image="$host/$repo:t" --restart=Never --command -- sleep 300
  run kubectl wait --for=condition=Ready pod/smoke-ecr --timeout=90s
  local pulled
  pulled="$(kubectl get pod smoke-ecr -o jsonpath='{.status.containerStatuses[0].imageID}' | sed 's/.*@//')"
  kubectl delete pod smoke-ecr --ignore-not-found >/dev/null 2>&1
  [ "$status" -eq 0 ]
  [ "$pushed" = "$pulled" ]
}

@test "POLICY: audit-binds detects a deliberately-exposed container (fail closed)" {
  command -v docker >/dev/null || skip "docker missing"
  docker rm -f floci-audit-test >/dev/null 2>&1 || true
  docker run -d --name floci-audit-test -p 0.0.0.0:15999:80 busybox:1.36 sleep 300 >/dev/null
  run "$REPO/scripts/audit-binds.sh"
  docker rm -f floci-audit-test >/dev/null 2>&1 || true
  [ "$status" -ne 0 ]
  [[ "$output" == *"floci-audit-test"* ]]
  [[ "$output" == *"0.0.0.0"* ]]
}

@test "POLICY: the emulator + ELB listener range are loopback-published, never 0.0.0.0" {
  command -v docker >/dev/null || skip "docker missing"
  run docker port floci
  [ "$status" -eq 0 ]
  [[ "$output" != *"0.0.0.0"* ]]
  [[ "$output" == *"127.0.0.1:${FLOCI_PORT:-4566}"* ]]
}
