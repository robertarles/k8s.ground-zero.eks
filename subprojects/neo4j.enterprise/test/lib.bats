#!/usr/bin/env bats
# Unit tests for the neo4j.enterprise pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset NE_NS NE_CLUSTER_NAME NEO4J_PASSWORD NE_CHART_VERSION NE_HTTP_LISTEN NE_BACKUP_DIR
  source "$SUBP/scripts/lib.sh"
}

@test "defaults" {
  [ "$(ne_ns)" = "neo4j-enterprise" ]
  [ "$(ne_cluster)" = "lab-cluster" ]
  [ "$(ne_password)" = "labpassword" ]
  [ "$(ne_secret)" = "neo4j-enterprise-auth" ]
  [ "$(ne_seed)" = "server-1" ]
}

@test "3 servers, seed is the first" {
  [ "$(ne_servers)" = "$(printf 'server-1\nserver-2\nserver-3')" ]
}

@test "http listen is inside the elb loopback range" {
  source "$SUBP/../elbv2/scripts/lib.sh"
  run listener_port_in_range "$(ne_http_listen)"
  [ "$status" -eq 0 ]
}

@test "overrides" {
  run bash -c 'export NE_NS=x NE_CLUSTER_NAME=y; source "'"$SUBP"'/scripts/lib.sh"; echo "$(ne_ns):$(ne_cluster)"'
  [ "$output" = "x:y" ]
}
