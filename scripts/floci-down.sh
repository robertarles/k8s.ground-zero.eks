#!/usr/bin/env bash
# Stop the Floci emulator. Keeps the persistent-state volume by default; pass
# --purge to also drop it (destroys emulated AWS state).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
set -a; . "$REPO/cluster/floci.env"; set +a
COMPOSE="$REPO/cluster/floci-compose.yaml"
export FLOCI_DATA_DIR="$REPO/.floci-data"

if [ "${1:-}" = "--purge" ]; then
  docker compose -f "$COMPOSE" down --volumes
else
  docker compose -f "$COMPOSE" down
fi
