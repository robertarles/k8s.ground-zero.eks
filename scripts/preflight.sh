#!/usr/bin/env bash
# Verify the environment can run the lab: required tools, a reachable Docker
# daemon (Colima on this machine), and Floci answering on its loopback endpoint.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"
[ -f "$REPO/cluster/floci.env" ] && set -a && . "$REPO/cluster/floci.env" && set +a

require_cmds docker aws kubectl jq || {
  echo "install the missing tools (see mise.toml / 'make deps')" >&2; exit 1; }

if ! docker info >/dev/null 2>&1; then
  echo "docker daemon not reachable — start Colima: 'colima start'" >&2
  exit 1
fi

ep="$(floci_endpoint)"
if ! curl -s -o /dev/null --max-time 3 "$ep"; then
  echo "Floci not reachable at $ep — run 'make floci-up'" >&2
  exit 1
fi

echo "preflight OK (docker up, Floci reachable at $ep)"
