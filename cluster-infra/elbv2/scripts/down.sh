#!/usr/bin/env bash
# Tear down the ALB, its listeners, all lab target groups (gz-*-tg), and the
# managed NodePort mirror services. Idempotent.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$ROOT/cluster/floci.env"; set +a
export AWS_ENDPOINT_URL="$(floci_endpoint)" AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export KUBECONFIG="$ROOT/.kube/config"

lbarn="$(aws elbv2 describe-load-balancers --names "$(elb_lb_name)" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null || true)"
if [ -n "${lbarn:-}" ] && [ "$lbarn" != "None" ]; then
  aws elbv2 delete-load-balancer --load-balancer-arn "$lbarn" >/dev/null 2>&1 || true
  echo "deleted load balancer $(elb_lb_name)"
fi

# Delete all lab target groups.
for tg in $(aws elbv2 describe-target-groups --query 'TargetGroups[?starts_with(TargetGroupName, `gz-`)].TargetGroupArn' --output text 2>/dev/null); do
  aws elbv2 delete-target-group --target-group-arn "$tg" >/dev/null 2>&1 || true
done

# Delete managed NodePort mirror services across namespaces.
kubectl delete svc -A -l elb-managed=true --ignore-not-found >/dev/null 2>&1 || true
echo "elbv2 torn down"
