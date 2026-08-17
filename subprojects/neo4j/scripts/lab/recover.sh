#!/usr/bin/env bash
# Disaster-recovery runbook: rebuild the `neo4j` database on all 3 cores from
# a host-side backup captured by `make backup`. This is for the case raft
# CANNOT self-heal — total loss of the cluster, or `make destroy` — where
# Neo4j's own docs are direct: "you must create a new cluster and restore the
# databases." A partial loss (1 of 3 cores) self-heals automatically via
# raft; that path is exercised by `make verify`, not this script.
#
# Exercised end-to-end live, 2026-08-17 (make backup -> genuine make
# destroy -> this script), which found and fixed two real bugs: a
# clustered restore needs existingDataSeedServer (not just
# existingData:'use'), and the DROP DATABASE step needed IF EXISTS for
# retry-safety. See RUNBOOK.md section 3 for the full drill.
#
# Imperative on purpose: cypher-shell DDL and kubectl cp are runtime
# operations, not infrastructure state — Terraform has nothing to declare
# here. `make up` (Terraform underneath) only gets us a fresh, empty cluster.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
SUB="$(cd "$HERE/../.." && pwd)"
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
# IF EXISTS: makes a re-run after a failed/partial recovery attempt safe --
# a prior run may have already dropped it (found live, 2026-08-17,
# k8s.ground-zero.eks-4qgs, retrying after the existingDataSeedServer fix
# below). Without it, re-running a failed recovery attempt fails immediately
# on this step instead of picking up where it left off.
cyq "$(nd_seed)" "DROP DATABASE neo4j IF EXISTS;"

while IFS= read -r s; do
  pod="${s}-0"
  echo "restoring backup onto $pod..."
  kubectl -n "$ns" cp "$artifact" "$ns/$pod:/backups/restore.backup"
  kubectl -n "$ns" exec "$pod" -- neo4j-admin database restore --expand-commands \
    --from-path=/backups/restore.backup --overwrite-destination neo4j
done <<<"$(nd_servers)"

echo "re-creating 'neo4j' from the restored on-disk data (one server coordinates)..."
# existingData:'use' alone isn't enough in a cluster -- Neo4j also requires
# naming WHICH server's on-disk copy to seed the others from
# (existingDataSeedServer), or it refuses with 51N41 "expecting either
# existingDataSeedServer or seedURI to be present" (found live, 2026-08-17,
# k8s.ground-zero.eks-4qgs). All 3 cores were just restored identically
# above, so any of them would do; the seed core is just a stable choice.
seed_pod="$(nd_seed)"
seedServerId="$(cyq "$seed_pod" "SHOW SERVERS YIELD serverId, address WHERE address STARTS WITH '$seed_pod.' RETURN serverId;" | tail -n +2 | tr -d '"')"
[ -n "$seedServerId" ] || { echo "could not resolve $seed_pod's serverId via SHOW SERVERS" >&2; exit 1; }
cyq "$seed_pod" "CREATE DATABASE neo4j OPTIONS { existingData: 'use', existingDataSeedServer: '$seedServerId' };"

echo "waiting for 'neo4j' to come online cluster-wide..."
for _ in $(seq 1 30); do
  cyq "$(nd_seed)" "SHOW DATABASE neo4j YIELD currentStatus;" 2>/dev/null | grep -qi online && break
  sleep 3
done

pod="$(nd_seed)-0"
echo "recover complete — verify with:"
echo "  kubectl -n $ns exec $pod -- cypher-shell -u neo4j -p '$pw' 'MATCH (n) RETURN count(n);'"
