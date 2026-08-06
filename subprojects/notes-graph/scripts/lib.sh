#!/usr/bin/env bash
# Pure helpers for the notes-graph (neo4j) subproject. Side-effect free,
# unit-tested. Reuses the repo-root lib.
_NG_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_NG_LIB_DIR/../../../scripts/lib.sh"

ng_ns()          { printf '%s' "${NG_NS:-notes-graph}"; }
ng_sts()         { printf '%s' "neo4j"; }
ng_pod()         { printf '%s' "neo4j-0"; }
# HTTP browser listener on the ALB (must be inside the loopback-published range).
ng_http_listen() { printf '%s' "${NG_HTTP_LISTEN:-8081}"; }
ng_password()    { printf '%s' "${NEO4J_PASSWORD:-notespassword}"; }
