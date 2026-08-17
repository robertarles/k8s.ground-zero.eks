#!/usr/bin/env bash
# THE exposure guard. Fail-closed.
#
# This laptop joins untrusted Wi-Fi, and Floci does not respect the "never bind
# 0.0.0.0" policy: its child containers (k3s API, ECR registry, ELBv2 listeners)
# publish on all interfaces and there is no config knob to stop them. So we
# detect it and refuse to proceed.
#
# Enumerates (1) every Floci-owned container's published bind addresses and
# (2) host LISTEN sockets on the lab's published ports, flags any that are not a
# specific address, and exits non-zero if any exposure is found — UNLESS
# ALLOW_EXPOSED=1 is set (explicit, acknowledged override).
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"

exposed=0
declare -a lab_ports=()

# (1) Docker: Floci-owned containers publishing on all-interfaces.
while IFS=$'\t' read -r name ports; do
  is_lab_container "$name" || continue
  while read -r host; do
    [ -n "$host" ] || continue
    if ! is_safe_bind "$host"; then
      printf 'EXPOSED: container %-24s publishes on %s (all-interfaces)\n' "$name" "$host"
      exposed=1
    fi
  done < <(printf '%s' "$ports" | port_bind_hosts)
  # remember the host ports this lab container publishes, for the lsof pass
  while read -r p; do lab_ports+=("$p"); done < <(
    printf '%s' "$ports" | tr ',' '\n' | grep -F -e '->' \
      | sed -E 's/->.*//; s/.*:([0-9]+)$/\1/')
done < <(docker ps --format '{{.Names}}\t{{.Ports}}' 2>/dev/null)

# (2) Host listeners on those ports bound to an all-interfaces address. On
# Colima the daemon forwards published ports to the host via an ssh tunnel;
# this catches that forward independently of what `docker ps` reports.
if have_cmd lsof && [ "${#lab_ports[@]}" -gt 0 ]; then
  # de-dupe ports
  mapfile -t uniq_ports < <(printf '%s\n' "${lab_ports[@]}" | sort -u)
  for p in "${uniq_ports[@]}"; do
    while read -r host; do
      [ -n "$host" ] || continue
      if ! is_safe_bind "$host"; then
        printf 'EXPOSED: host listener on port %-6s bound to %s (all-interfaces)\n' "$p" "$host"
        exposed=1
      fi
    done < <(lsof -nP -iTCP:"$p" -sTCP:LISTEN 2>/dev/null | lsof_bind_hosts)
  done
fi

if [ "$exposed" -eq 0 ]; then
  echo "audit-binds OK — no all-interfaces exposure on Floci-owned resources"
  exit 0
fi

echo
echo "How to shut it:"
echo "  - Floci emulator (4566): 'make floci-down' then 'make floci-up' (loopback compose)"
echo "  - k3s API / ELB child containers: Floci hardcodes 0.0.0.0; either"
echo "    'make cluster-down' to remove them, or apply the pf backstop ('make pf-protect')"
echo "    which blocks inbound to lab ports on non-loopback interfaces."
echo "  - ECR registry child container: 'make cluster-down' does NOT remove this one"
echo "    (it outlives the cluster on purpose — see the note it prints); the pf"
echo "    backstop covers it in the meantime, or 'docker rm -f $(ecr_container)' directly."
echo

if [ "${ALLOW_EXPOSED:-0}" = "1" ]; then
  echo "ALLOW_EXPOSED=1 set — proceeding despite exposure. Do NOT do this on untrusted Wi-Fi."
  exit 0
fi

echo "REFUSING to proceed while exposed. Re-run with ALLOW_EXPOSED=1 to override." >&2
exit 1
