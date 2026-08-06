#!/usr/bin/env bash
# Port-forward neo4j to the host loopback (foreground): 7474 browser, 7687 bolt.
# Retries on drop. The ALB exposes the browser too (make expose); Bolt needs this.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

while true; do
  kubectl -n "$(ng_ns)" rollout status statefulset/neo4j --timeout=600s || { sleep 3; continue; }
  echo "forwarding 127.0.0.1:7474 (browser) and 127.0.0.1:7687 (bolt)"
  kubectl -n "$(ng_ns)" port-forward --address 127.0.0.1 svc/neo4j 7474:7474 7687:7687 || true
  echo "port-forward exited; retrying..."; sleep 2
done
