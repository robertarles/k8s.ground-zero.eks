#!/usr/bin/env bats
# Unit tests for the ELBv2 subproject's pure helpers. No cluster required.

setup() {
  SUBP="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset ELB_NAME NS ELB_PORT_MIN ELB_PORT_MAX
  source "$SUBP/scripts/lib.sh"
}

@test "lb name / namespace defaults" {
  [ "$(elb_lb_name)" = "gz-alb" ]
  [ "$(elb_ns)" = "elbv2-demo" ]
}

@test "listener_port_in_range honors the loopback-published range" {
  run listener_port_in_range 8080; [ "$status" -eq 0 ]
  run listener_port_in_range 8099; [ "$status" -eq 0 ]
  run listener_port_in_range 8079; [ "$status" -ne 0 ]
  run listener_port_in_range 8100; [ "$status" -ne 0 ]
  run listener_port_in_range abc;  [ "$status" -ne 0 ]
}

@test "tg_name / managed_svc naming" {
  [ "$(tg_name web-a)" = "gz-web-a-tg" ]
  [ "$(managed_svc web-a)" = "elb-web-a" ]
}

@test "routes_clean strips comments and blanks" {
  run bash -c 'source "'"$SUBP"'/scripts/lib.sh"; printf "# c\n\nweb 8080 ns svc 80 /\n" | routes_clean'
  [ "$output" = "web 8080 ns svc 80 /" ]
}

@test "route_sources lists routes.conf then sibling fragments" {
  run bash -c 'source "'"$SUBP"'/scripts/lib.sh"; route_sources /repo | head -1'
  [ "$output" = "/repo/cluster-infra/elbv2/routes.conf" ]
}

@test "reuses root lib helpers (is_safe_bind)" {
  run is_safe_bind 0.0.0.0; [ "$status" -ne 0 ]
  run is_safe_bind 127.0.0.1; [ "$status" -eq 0 ]
}
