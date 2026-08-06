#!/usr/bin/env bash
# Back up the k3s data volume (floci-eks-<cluster>) to a host persistence root.
# This is the lab's durability mechanism: Floci drops the volume on
# delete-cluster, so an explicit copy is how data survives a recreate. Uses a
# throwaway container to tar the named volume (docker has no `volume export`).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$REPO/cluster/floci.env"; set +a

vol="$(eks_container)"                       # volume name == container name
dest="${HOST_DATA_DIR:-$HOME/.local/share/floci-eks}/backups"
mkdir -p "$dest"
out="$dest/${vol}.tar.gz"

docker volume inspect "$vol" >/dev/null 2>&1 || { echo "volume '$vol' not found (is the cluster up?)" >&2; exit 1; }

docker run --rm -v "$vol":/data:ro -v "$dest":/backup busybox:1.36 \
  tar czf "/backup/${vol}.tar.gz" -C /data .
echo "backed up volume '$vol' -> $out"
