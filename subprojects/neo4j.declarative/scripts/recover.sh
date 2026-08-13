#!/usr/bin/env bash
# Disaster-recovery runbook: rebuild the `neo4j` database on all 3 cores from
# a host-side backup captured by `make backup`. This is for the case raft
# CANNOT self-heal — total loss of the cluster, or `make destroy` — where
# Neo4j's own docs are direct: "you must create a new cluster and restore the
# databases." A partial loss (1 of 3 cores) self-heals automatically via
# raft; that path is exercised by `make verify`, not this script.
#
# FIRST CUT, carried over from neo4j.enterprise/scripts/recover.sh unchanged
# in sequencing: synthesized from Neo4j's documented standalone-restore and
# clustered-restore procedures, checked against current docs but NOT yet
# exercised end-to-end in this repo. Validate it with a real drill before
# relying on it during an actual incident.
#
# Imperative on purpose: cypher-shell DDL and kubectl cp are runtime
# operations, not infrastructure state — Terraform has nothing to declare
# here. `make up` (Terraform underneath) only gets us a fresh, empty cluster.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
SUB="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(nd_ns)"; pw="$(nd_password)"

src="${1:-$(ls -1dt "$(nd_backup_dir)"/*/ 2>/dev/null | head -1)}"
[ -n "$src" ] && [ -d "$src" ] || { echo "usage: $0 <backup-dir>  (or run 'make backup' first)" >&2; exit 1; }
artifact="$(find "$src" -maxdepth 2 -name '*.backup' | head -1)"
[ -n "$artifact" ] || { echo "no .backup artifact found under $src" >&2; exit 1; }
echo "restoring from: $artifact"

make -C "$SUB" up # ensure a fresh 3/3-core cluster exists before restoring into it

cyq() { kubectl -n "$ns" exec "${1}-0" -- cypher-shell -u neo4j -p "$pw" -d system --format plain "$2"; }

echo "dropping the empty bootstrap 'neo4j' database cluster-wide..."
cyq "$(nd_seed)" "DROP DATABASE neo4j;"

while IFS= read -r s; do
  pod="${s}-0"
  echo "restoring backup onto $pod..."
  kubectl -n "$ns" cp "$artifact" "$ns/$pod:/backups/restore.backup"
  kubectl -n "$ns" exec "$pod" -- neo4j-admin database restore --expand-commands \
    --from-path=/backups/restore.backup --overwrite-destination neo4j
done <<<"$(nd_servers)"

echo "re-creating 'neo4j' from the restored on-disk data (one server coordinates)..."
cyq "$(nd_seed)" "CREATE DATABASE neo4j OPTIONS { existingData: 'use' };"

echo "waiting for 'neo4j' to come online cluster-wide..."
for _ in $(seq 1 30); do
  cyq "$(nd_seed)" "SHOW DATABASE neo4j YIELD currentStatus;" 2>/dev/null | grep -qi online && break
  sleep 3
done

pod="$(nd_seed)-0"
echo "recover complete — verify with:"
echo "  kubectl -n $ns exec $pod -- cypher-shell -u neo4j -p '$pw' 'MATCH (n) RETURN count(n);'"
