#!/usr/bin/env bash
# Pure helpers for the ELBv2 subproject. Side-effect free, unit-tested. Reuses
# the repo-root lib for generic helpers (is_valid_port, is_safe_bind, cluster,
# eks_container, ...).
_ELB_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_ELB_LIB_DIR/../../../scripts/lib.sh"

elb_lb_name()  { printf '%s' "${ELB_NAME:-gz-alb}"; }
elb_ns()       { printf '%s' "${NS:-elbv2-demo}"; }
elb_port_min() { printf '%s' "${ELB_PORT_MIN:-8080}"; }
elb_port_max() { printf '%s' "${ELB_PORT_MAX:-8099}"; }

# A listener port must be a valid port inside the loopback-published range
# (cluster/floci-compose.yaml). Outside the range it would bind inside the floci
# container but be unreachable from the host — fail closed.
listener_port_in_range() {
  is_valid_port "$1" || return 1
  [ "$1" -ge "$(elb_port_min)" ] && [ "$1" -le "$(elb_port_max)" ]
}

# AWS resource names derived from a route name (<=32 chars, alnum/hyphen).
tg_name()      { printf 'gz-%s-tg' "$1"; }
managed_svc()  { printf 'elb-%s' "$1"; }

# Strip comments and blank lines from a routes file on stdin.
routes_clean() { sed -E 's/#.*$//' | awk 'NF'; }

# Route sources: this subproject's routes.conf first, then every sibling
# workload/infra subproject's own elb-routes.conf fragment (the
# per-subproject include). Scans both subprojects/ (deployable
# workloads/training) and cluster-infra/ (lab-only Bootstrap infra, e.g.
# gitops exposing Gitea + the ArgoCD UI) since either can contribute a route.
route_sources() {
  local root="$1" f
  printf '%s\n' "$root/cluster-infra/elbv2/routes.conf"
  for f in "$root"/subprojects/*/elb-routes.conf "$root"/cluster-infra/*/elb-routes.conf; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
}
