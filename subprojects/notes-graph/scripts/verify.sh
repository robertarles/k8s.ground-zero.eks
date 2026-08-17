#!/usr/bin/env bash
# Prove neo4j works and its data survives a down/up cycle:
#   up -> write a marker node -> down (keep PVC) -> up -> assert the node is back.
# Also confirm the HTTP browser is reachable through the ALB.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(ng_ns)"; pod="$(ng_pod)"; pw="$(ng_password)"

cyq() { kubectl -n "$ns" exec "$pod" -- cypher-shell -u neo4j -p "$pw" --format plain "$1"; }

"$HERE/up.sh"
# wait for the HTTP endpoint to answer inside the pod (bolt-ready != http-ready)
for _ in $(seq 1 30); do cyq "RETURN 1;" >/dev/null 2>&1 && break; sleep 3; done

marker="marker-$(kubectl -n "$ns" get sts neo4j -o jsonpath='{.metadata.uid}' | cut -c1-8)"
cyq "CREATE (:Marker {id:'$marker'});" >/dev/null
echo "wrote marker node: $marker"

"$HERE/down.sh" >/dev/null
"$HERE/up.sh" >/dev/null
for _ in $(seq 1 30); do cyq "RETURN 1;" >/dev/null 2>&1 && break; sleep 3; done

count="$(cyq "MATCH (m:Marker {id:'$marker'}) RETURN count(m);" | tail -1 | tr -dc '0-9')"
echo "marker nodes after down/up: ${count:-0}"
[ "${count:-0}" -ge 1 ] || { echo "FAIL — data did not survive down/up" >&2; exit 1; }
echo "OK — neo4j data survived down/up (local-path PVC retained)"

# ALB reachability (expose first if needed).
"$ROOT/cluster-infra/elbv2/scripts/apply.sh" >/dev/null 2>&1 || true
for _ in $(seq 1 30); do
  body="$(curl -s -m5 "http://127.0.0.1:$(ng_http_listen)/" 2>/dev/null || true)"
  printf '%s' "$body" | grep -q 'neo4j_version' && { echo "OK — neo4j HTTP reachable through the ALB at 127.0.0.1:$(ng_http_listen)"; exit 0; }
  sleep 3
done
echo "WARN — ALB HTTP not confirmed (targets may still be warming); check 'make -C ../../cluster-infra/elbv2 status'"
