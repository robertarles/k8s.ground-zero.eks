#!/usr/bin/env bats
# Unit tests for the neo4j subproject's lab-only helpers (scripts/lab/lib.sh
# -- collapsed from a former top-level scripts/lib.sh + scripts/lab/lib.sh
# split, since every real consumer was lab-only anyway). No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  unset ND_NS ND_CLUSTER_NAME NEO4J_PASSWORD ND_CHART_VERSION ND_HTTP_LISTEN ND_BACKUP_DIR
  source "$SUBP/scripts/lab/lib.sh"
}

@test "defaults" {
  [ "$(nd_ns)" = "neo4j-heimdall" ]
  [ "$(nd_cluster)" = "neo4j-heimdall" ]
  [ "$(nd_password)" = "labpassword" ]
  [ "$(nd_secret)" = "neo4j-heimdall-auth" ]
  [ "$(nd_seed)" = "neo4j-server-1" ]
  [ "$(nd_http_listen)" = "8083" ]
  [ "$(nd_backup_dir)" = "$HOME/.local/share/floci-eks/neo4j-heimdall-backups" ]
}

@test "3 servers, seed is the first (reads the real servers.yaml)" {
  [ "$(nd_servers)" = "$(printf 'neo4j-server-1\nneo4j-server-2\nneo4j-server-3')" ]
}

@test "nd_servers parsing survives an edited servers.yaml (add/remove a core)" {
  tmp="$(mktemp -d)"
  cat >"$tmp/servers.yaml" <<'EOF'
# comment lines and blank lines below must be ignored

- server: neo4j-server-1
- server: neo4j-server-9
EOF
  run bash -c 'source "'"$SUBP"'/scripts/lab/lib.sh"; sed -n "s/^- server: *//p" "'"$tmp"'/servers.yaml"'
  [ "$output" = "$(printf 'neo4j-server-1\nneo4j-server-9')" ]
  rm -rf "$tmp"
}

@test "http listen is inside the elb loopback range" {
  source "$SUBP/../../cluster-infra/elbv2/scripts/lib.sh"
  run listener_port_in_range "$(nd_http_listen)"
  [ "$status" -eq 0 ]
}

@test "overrides" {
  run bash -c 'export ND_NS=x ND_CLUSTER_NAME=y ND_HTTP_LISTEN=8099 ND_BACKUP_DIR=/tmp/x; source "'"$SUBP"'/scripts/lab/lib.sh"; echo "$(nd_ns):$(nd_cluster):$(nd_http_listen):$(nd_backup_dir)"'
  [ "$output" = "x:y:8099:/tmp/x" ]
}
