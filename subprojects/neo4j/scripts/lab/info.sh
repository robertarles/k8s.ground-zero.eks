#!/usr/bin/env bash
# Print connection info for the neo4j-heimdall cluster: URLs + default
# credentials. No browser. This is the 'info' half of this repo's
# status/info split: 'status' is health only (safe to run in a loop),
# 'info' is connection details, so secrets don't get re-printed on every
# routine health check. Lab-only (default lab password).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"

echo "HTTP browser + bolt (localhost, forwarded automatically by 'make up'): http://127.0.0.1:7474/browser/  bolt://127.0.0.1:7687"
echo "HTTP browser (via ALB, optional alt path): http://127.0.0.1:$(nd_http_listen)/browser/  (needs 'make expose' to have run at least once)"
echo "login: neo4j / $(nd_password)  (secret: $(nd_secret) in namespace $(nd_ns))"
