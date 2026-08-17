#!/usr/bin/env bash
# Prove the datapath: wait for targets healthy, then curl the ALB listener on the
# host and assert path rules route to the two backends.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$ROOT/cluster/floci.env"; set +a
export AWS_ENDPOINT_URL="$(floci_endpoint)" AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

echo -n "waiting for targets healthy "
for _ in $(seq 1 30); do
  states="$(for tg in $(aws elbv2 describe-target-groups --query 'TargetGroups[?starts_with(TargetGroupName, `gz-`)].TargetGroupArn' --output text 2>/dev/null); do
    aws elbv2 describe-target-health --target-group-arn "$tg" --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text 2>/dev/null
  done)"
  if [ -n "$states" ] && ! printf '%s' "$states" | grep -qv healthy; then echo "— healthy"; break; fi
  echo -n "."; sleep 3
done

fail=0
check() { # url expected-substring
  local body; body="$(curl -s -m5 "$1" 2>/dev/null || true)"
  if printf '%s' "$body" | grep -q "$2"; then
    echo "OK   $1 -> $2"
  else
    echo "FAIL $1 (expected $2); got: $(printf '%s' "$body" | tr '\n' ' ' | cut -c1-80)"; fail=1
  fi
}

check "http://127.0.0.1:8080/"  "Hostname: whoami-a"
check "http://127.0.0.1:8080/b" "Hostname: whoami-b"

[ "$fail" -eq 0 ] && echo "ELBv2 datapath + path routing verified" || { echo "verification failed" >&2; exit 1; }
