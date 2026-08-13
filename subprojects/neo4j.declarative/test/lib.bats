#!/usr/bin/env bats
# Unit tests for the neo4j.declarative pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset ND_NS ND_CLUSTER_NAME NEO4J_PASSWORD ND_CHART_VERSION ND_HTTP_LISTEN ND_BACKUP_DIR
  source "$SUBP/scripts/lib.sh"
}

@test "defaults" {
  [ "$(nd_ns)" = "neo4j-declarative" ]
  [ "$(nd_cluster)" = "declarative-cluster" ]
  [ "$(nd_password)" = "labpassword" ]
  [ "$(nd_secret)" = "neo4j-declarative-auth" ]
  [ "$(nd_seed)" = "server-1" ]
}

@test "3 servers, seed is the first" {
  [ "$(nd_servers)" = "$(printf 'server-1\nserver-2\nserver-3')" ]
}

@test "http listen is inside the elb loopback range" {
  source "$SUBP/../elbv2/scripts/lib.sh"
  run listener_port_in_range "$(nd_http_listen)"
  [ "$status" -eq 0 ]
}

@test "overrides" {
  run bash -c 'export ND_NS=x ND_CLUSTER_NAME=y; source "'"$SUBP"'/scripts/lib.sh"; echo "$(nd_ns):$(nd_cluster)"'
  [ "$output" = "x:y" ]
}
