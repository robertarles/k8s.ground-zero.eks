#!/usr/bin/env bash
# Port-forward the seed core to the host loopback: 7474 browser, 7687 bolt.
# Retries on drop.
#
# No args: runs in the foreground (blocks, ctrl-c to stop) -- useful to watch
# reconnects live or when troubleshooting.
#
# --daemon: (idempotent) starts the same loop in the background and returns
# immediately. This is what 'make up' calls so the cluster is reachable on
# localhost with no separate 'make forward' step. Tracked via .state/*.pid.
#
# --stop: stops a --daemon-started background forward, if one is running.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(nd_ns)"; seed="$(nd_seed)"

STATE_DIR="$HERE/../../.state"
PIDFILE="$STATE_DIR/forward.pid"
KPIDFILE="$STATE_DIR/forward.kubectl.pid"
LOGFILE="$STATE_DIR/forward.log"

stop() {
  local stopped=0
  if [[ -f "$KPIDFILE" ]] && kill -0 "$(cat "$KPIDFILE")" 2>/dev/null; then
    kill "$(cat "$KPIDFILE")" 2>/dev/null || true
    stopped=1
  fi
  if [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    kill "$(cat "$PIDFILE")" 2>/dev/null || true
    stopped=1
  fi
  rm -f "$PIDFILE" "$KPIDFILE"
  if [[ "$stopped" -eq 1 ]]; then
    echo "stopped background port-forward"
  else
    echo "no background port-forward running"
  fi
}

case "${1:-}" in
  --stop)
    stop
    exit 0
    ;;
  --daemon)
    mkdir -p "$STATE_DIR"
    if [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
      echo "background port-forward already running (pid $(cat "$PIDFILE")): http://127.0.0.1:7474/browser/  bolt://127.0.0.1:7687"
      exit 0
    fi
    nohup "$0" >"$LOGFILE" 2>&1 &
    echo $! > "$PIDFILE"
    disown
    for _ in $(seq 1 30); do
      curl -sf -o /dev/null -m1 http://127.0.0.1:7474 && break
      sleep 1
    done
    echo "background port-forward started (pid $(cat "$PIDFILE"), log: $LOGFILE): http://127.0.0.1:7474/browser/  bolt://127.0.0.1:7687"
    exit 0
    ;;
esac

while true; do
  kubectl -n "$ns" rollout status statefulset/"$seed" --timeout=600s || { sleep 3; continue; }
  echo "forwarding 127.0.0.1:7474 (browser) and 127.0.0.1:7687 (bolt) -> $seed"
  kubectl -n "$ns" port-forward --address 127.0.0.1 "svc/$seed" 7474:7474 7687:7687 &
  kpid=$!
  mkdir -p "$STATE_DIR"
  echo "$kpid" > "$KPIDFILE" 2>/dev/null || true
  wait "$kpid" || true
  echo "port-forward exited; retrying..."; sleep 2
done
