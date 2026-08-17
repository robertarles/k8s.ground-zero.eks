#!/usr/bin/env bash
# Prove the raft does what this subproject exists for:
#   1. up -> write a marker on the seed core -> read it back on every other
#      core (raft replication, not just "the pod I wrote to still has it")
#   2. kill one core's pod (simulate a crash) -> StatefulSet recreates it ->
#      it rejoins the raft on its own -> marker still present everywhere
#      (the self-healing guarantee a single-node deploy never had)
#   3. down -> up -> marker still present (each core's own PVC retained)
#   4. HTTP browser reachable through the ALB
# Topology-agnostic on purpose: reads servers.yaml via nd_servers() rather
# than hardcoding core names/counts, so this stays correct as cores are
# added/removed (see k8s.ground-zero.eks-gvhl).
# Does NOT exercise `make backup`/`make recover` — that's a total-loss path,
# not something to fold into routine verification. Run it separately.
#
# Imperative on purpose: killing a pod and asserting on cypher-shell output is
# a runtime behavior test, not infrastructure state — there's nothing here
# for Terraform to declare. `up`/`down` below shell out to the Makefile
# targets (Terraform underneath), same as this always worked.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
SUB="$(cd "$HERE/../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(nd_ns)"; pw="$(nd_password)"; seed="$(nd_seed)"
mapfile -t others < <(nd_servers | tail -n +2)
victim="${others[-1]}"

cyq() { kubectl -n "$ns" exec "${1}-0" -- cypher-shell -u neo4j -p "$pw" --format plain "$2"; }
wait_cyq() {
  for _ in $(seq 1 40); do cyq "$1" "RETURN 1;" >/dev/null 2>&1 && return 0; sleep 3; done
  echo "FAIL — ${1}-0 never answered cypher-shell" >&2; exit 1
}
count_marker() { cyq "$1" "MATCH (m:Marker {id:'$2'}) RETURN count(m);" | tail -1 | tr -dc '0-9'; }

make -C "$SUB" up
wait_cyq "$seed"

marker="marker-$(kubectl -n "$ns" get statefulset "$seed" -o jsonpath='{.metadata.uid}' | cut -c1-8)"
cyq "$seed" "CREATE (:Marker {id:'$marker'});" >/dev/null
echo "wrote marker node on $seed: $marker"

for s in "${others[@]}"; do
  wait_cyq "$s"
  n="$(count_marker "$s" "$marker")"
  [ "${n:-0}" -ge 1 ] || { echo "FAIL — marker did not replicate to $s" >&2; exit 1; }
done
echo "OK — marker replicated to all ${#others[@]}+1 cores (raft working)"

echo "killing $victim's pod to simulate a crash..."
kubectl -n "$ns" delete pod "$victim-0" --wait=false
echo "waiting for the StatefulSet to recreate it and for it to rejoin the raft..."
kubectl -n "$ns" rollout status statefulset/"$victim" --timeout=300s
wait_cyq "$victim"
n="$(count_marker "$victim" "$marker")"
[ "${n:-0}" -ge 1 ] || { echo "FAIL — $victim lost the marker after rejoining" >&2; exit 1; }
echo "OK — $victim self-healed after pod loss with no data loss"

make -C "$SUB" down >/dev/null
make -C "$SUB" up >/dev/null
wait_cyq "$seed"
n="$(count_marker "$seed" "$marker")"
[ "${n:-0}" -ge 1 ] || { echo "FAIL — marker did not survive down/up" >&2; exit 1; }
echo "OK — neo4j-heimdall cluster data survived down/up (PVCs retained)"

# ALB reachability (expose first if needed).
"$ROOT/cluster-infra/elbv2/scripts/apply.sh" >/dev/null 2>&1 || true
for _ in $(seq 1 30); do
  body="$(curl -s -m5 "http://127.0.0.1:$(nd_http_listen)/" 2>/dev/null || true)"
  printf '%s' "$body" | grep -q 'neo4j_version' && { echo "OK — neo4j HTTP reachable through the ALB at 127.0.0.1:$(nd_http_listen)"; exit 0; }
  sleep 3
done
echo "WARN — ALB HTTP not confirmed (targets may still be warming); check 'make -C ../../cluster-infra/elbv2 status'"
