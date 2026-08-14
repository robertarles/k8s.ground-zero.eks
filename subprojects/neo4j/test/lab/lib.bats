#!/usr/bin/env bats
# Unit tests for the neo4j subproject's lab-only helpers (scripts/lab/lib.sh).
# No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  unset ND_HTTP_LISTEN ND_BACKUP_DIR
  source "$SUBP/scripts/lab/lib.sh"
}

@test "defaults" {
  [ "$(nd_http_listen)" = "8083" ]
  [ "$(nd_backup_dir)" = "$HOME/.local/share/floci-eks/neo4j-heimdall-backups" ]
}

@test "http listen is inside the elb loopback range" {
  source "$SUBP/../elbv2/scripts/lib.sh"
  run listener_port_in_range "$(nd_http_listen)"
  [ "$status" -eq 0 ]
}

@test "overrides" {
  run bash -c 'export ND_HTTP_LISTEN=8099 ND_BACKUP_DIR=/tmp/x; source "'"$SUBP"'/scripts/lab/lib.sh"; echo "$(nd_http_listen):$(nd_backup_dir)"'
  [ "$output" = "8099:/tmp/x" ]
}
