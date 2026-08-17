#!/usr/bin/env bash
# Print connection info for the notes-graph neo4j instance: URLs + default
# credentials. No browser, no port-forward. This is the 'info' half of this
# repo's status/info split: 'status' is health only (safe to run in a loop),
# 'info' is connection details, so secrets don't get re-printed on every
# routine health check.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"

echo "HTTP browser (via ALB, persistent): http://127.0.0.1:$(ng_http_listen)/browser/  (needs 'make expose' to have run at least once)"
echo "Bolt + browser (foreground port-forward): 'make forward', then bolt://127.0.0.1:7687 / http://127.0.0.1:7474"
echo "login: neo4j / $(ng_password)  (namespace $(ng_ns))"
