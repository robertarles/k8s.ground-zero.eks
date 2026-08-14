#!/usr/bin/env bash
# Port-forward the seed core to the host loopback (foreground): 7474 browser,
# 7687 bolt. Retries on drop. The ALB exposes the browser too (make expose);
# Bolt (and any cluster-aware driver routing) needs this instead.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(nd_ns)"; seed="$(nd_seed)"

while true; do
  kubectl -n "$ns" rollout status statefulset/"$seed" --timeout=600s || { sleep 3; continue; }
  echo "forwarding 127.0.0.1:7474 (browser) and 127.0.0.1:7687 (bolt) -> $seed"
  kubectl -n "$ns" port-forward --address 127.0.0.1 "svc/$seed" 7474:7474 7687:7687 || true
  echo "port-forward exited; retrying..."; sleep 2
done
