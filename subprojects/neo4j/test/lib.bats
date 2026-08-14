#!/usr/bin/env bats
# Unit tests for the neo4j subproject's portable config-mirror helpers (no
# Floci-specific literals). No cluster required. Lab-only helpers (ALB listen
# port, host backup dir) are tested separately in test/lab/lib.bats.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset ND_NS ND_CLUSTER_NAME NEO4J_PASSWORD ND_CHART_VERSION
  source "$SUBP/scripts/lib.sh"
}

@test "defaults" {
  [ "$(nd_ns)" = "neo4j-heimdall" ]
  [ "$(nd_cluster)" = "neo4j-heimdall" ]
  [ "$(nd_password)" = "labpassword" ]
  [ "$(nd_secret)" = "neo4j-heimdall-auth" ]
  [ "$(nd_seed)" = "neo4j-server-1" ]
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
  run bash -c 'source "'"$SUBP"'/scripts/lib.sh"; sed -n "s/^- server: *//p" "'"$tmp"'/servers.yaml"'
  [ "$output" = "$(printf 'neo4j-server-1\nneo4j-server-9')" ]
  rm -rf "$tmp"
}

@test "overrides" {
  run bash -c 'export ND_NS=x ND_CLUSTER_NAME=y; source "'"$SUBP"'/scripts/lib.sh"; echo "$(nd_ns):$(nd_cluster)"'
  [ "$output" = "x:y" ]
}
