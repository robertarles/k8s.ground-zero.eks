#!/usr/bin/env bash
# Bring Floci up from the pinned, loopback-only compose file (idempotent).
# If a non-compose `floci` container is already running (e.g. from `floci start`,
# which binds 0.0.0.0), replace it so the emulator is loopback-bound.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"
set -a; . "$REPO/cluster/floci.env"; set +a
COMPOSE="$REPO/cluster/floci-compose.yaml"

# Anchor Floci's state dir at the repo root regardless of the relative value in
# floci.env — compose would otherwise resolve it against cluster/.
export FLOCI_DATA_DIR="$REPO/.floci-data"
mkdir -p "$FLOCI_DATA_DIR"

name="$(floci_container)"
if docker inspect "$name" >/dev/null 2>&1; then
  managed="$(docker inspect "$name" \
    --format '{{index .Config.Labels "com.docker.compose.project"}}' 2>/dev/null || true)"
  if [ -z "$managed" ]; then
    echo "replacing non-compose '$name' container (enforcing loopback bind)"
    docker rm -f "$name" >/dev/null
  fi
fi

docker compose -f "$COMPOSE" up -d --remove-orphans

echo -n "waiting for Floci at $(floci_endpoint) "
for _ in $(seq 1 30); do
  if curl -s -o /dev/null --max-time 2 "$(floci_endpoint)"; then
    echo "— ready"; exit 0
  fi
  echo -n "."; sleep 1
done
echo; echo "Floci did not become reachable at $(floci_endpoint)" >&2
exit 1
