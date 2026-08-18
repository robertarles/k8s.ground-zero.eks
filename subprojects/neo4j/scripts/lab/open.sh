#!/usr/bin/env bash
# Open the neo4j browser in the default browser. 'make up' already starts a
# background port-forward to 127.0.0.1:7474, so this needs no separate
# expose/forward step. Checks reachability first and fails closed with an
# actionable checklist instead of opening a tab to a dead connection.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
source "$HERE/lib.sh"

url="http://127.0.0.1:7474/browser/"

if ! curl -sf -o /dev/null -m5 "$url"; then
  cat >&2 <<EOF
neo4j browser not reachable yet at $url

Checklist:
  1. Cluster substrate up?        make -C $ROOT cluster-up
  2. Applications applied?        make up      (also starts the background port-forward)
  3. Forward still running?       scripts/lab/forward.sh --daemon  (re-start if it died)
  4. Current state:               make status

If those all look fine, ArgoCD may still be mid-sync — 'make status' shows
Application sync/health; give it a minute and retry.
EOF
  exit 1
fi

echo "Opening $url"
open "$url" 2>/dev/null || echo "no 'open' command found on this system — visit: $url"
