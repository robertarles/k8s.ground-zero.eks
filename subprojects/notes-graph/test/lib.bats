#!/usr/bin/env bats
# Unit tests for the notes-graph pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset NG_NS NG_HTTP_LISTEN NEO4J_PASSWORD
  source "$SUBP/scripts/lib.sh"
}

@test "defaults" {
  [ "$(ng_ns)" = "notes-graph" ]
  [ "$(ng_sts)" = "neo4j" ]
  [ "$(ng_pod)" = "neo4j-0" ]
  [ "$(ng_http_listen)" = "8081" ]
  [ "$(ng_password)" = "notespassword" ]
}

@test "http listen is inside the elb loopback range" {
  source "$SUBP/../../cluster-infra/elbv2/scripts/lib.sh"
  run listener_port_in_range "$(ng_http_listen)"
  [ "$status" -eq 0 ]
}

@test "overrides" {
  run bash -c 'export NG_NS=x NG_HTTP_LISTEN=8090; source "'"$SUBP"'/scripts/lib.sh"; echo "$(ng_ns):$(ng_http_listen)"'
  [ "$output" = "x:8090" ]
}
