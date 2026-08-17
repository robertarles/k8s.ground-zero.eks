#!/usr/bin/env bash
# Show the ALB, its listeners, target-group health, and managed mirror services.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$ROOT/cluster/floci.env"; set +a
export AWS_ENDPOINT_URL="$(floci_endpoint)" AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export KUBECONFIG="$ROOT/.kube/config"

echo "== load balancer =="
aws elbv2 describe-load-balancers --names "$(elb_lb_name)" \
  --query 'LoadBalancers[0].{Name:LoadBalancerName,DNS:DNSName,State:State.Code}' --output table 2>/dev/null || echo "(none)"

echo "== target health =="
for tg in $(aws elbv2 describe-target-groups --query 'TargetGroups[?starts_with(TargetGroupName, `gz-`)].TargetGroupArn' --output text 2>/dev/null); do
  nm=$(aws elbv2 describe-target-groups --target-group-arns "$tg" --query 'TargetGroups[0].TargetGroupName' --output text)
  h=$(aws elbv2 describe-target-health --target-group-arn "$tg" --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text 2>/dev/null)
  printf '  %-24s %s\n' "$nm" "$h"
done

echo "== managed mirror services =="
kubectl get svc -A -l elb-managed=true 2>/dev/null || true
