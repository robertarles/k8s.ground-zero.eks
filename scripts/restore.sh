#!/usr/bin/env bash
# Restore the k3s data volume (floci-eks-<cluster>) from a host backup.
#
# The k3s container must be STOPPED (the cluster deleted) while restoring, then
# recreated so it picks up the restored data. Typical flow:
#   make backup
#   make cluster-down
#   scripts/restore.sh          # repopulate the (recreated) named volume
#   make cluster-up
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$REPO/cluster/floci.env"; set +a

vol="$(eks_container)"
src="${HOST_DATA_DIR:-$HOME/.local/share/floci-eks}/backups/${vol}.tar.gz"
[ -f "$src" ] || { echo "no backup at $src — run 'make backup' first" >&2; exit 1; }

if docker ps --format '{{.Names}}' | grep -qx "$vol"; then
  echo "refusing to restore while '$vol' is running — 'make cluster-down' first" >&2; exit 1
fi

docker volume create "$vol" >/dev/null
docker run --rm -v "$vol":/data -v "$(dirname "$src")":/backup busybox:1.36 \
  sh -c "rm -rf /data/* && tar xzf /backup/$(basename "$src") -C /data"
echo "restored volume '$vol' from $src — now run 'make cluster-up'"
