#!/usr/bin/env bash
# Create (idempotently) the emulated EKS cluster and wait until it is ACTIVE.
#
# Interim implementation via the aws CLI, which is verified to work against
# Floci 1.6.0. PLAN §4/§2 prefers Terraform (cluster/cluster.tf) — that is
# tracked as the remaining P2 work; this script keeps `make cluster-up` usable
# end-to-end in the meantime.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"
set -a; . "$REPO/cluster/floci.env"; set +a

export AWS_ENDPOINT_URL="$(floci_endpoint)"
export AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

name="$(cluster)"
if aws eks describe-cluster --name "$name" >/dev/null 2>&1; then
  echo "cluster '$name' already exists"
else
  echo "creating cluster '$name' (k8s ${KUBERNETES_VERSION:-1.29})..."
  aws eks create-cluster --name "$name" \
    --role-arn "arn:aws:iam::$(aws_account):role/eks-role" \
    --resources-vpc-config subnetIds=subnet-11111111,securityGroupIds=sg-11111111 \
    --kubernetes-version "${KUBERNETES_VERSION:-1.29}" >/dev/null
fi

echo -n "waiting for ACTIVE "
st=""
for _ in $(seq 1 60); do
  st="$(aws eks describe-cluster --name "$name" --query 'cluster.status' --output text 2>/dev/null || echo PENDING)"
  [ "$st" = "ACTIVE" ] && { echo "— ok"; break; }
  echo -n "."; sleep 3
done
[ "$st" = "ACTIVE" ] || { echo; echo "cluster '$name' did not become ACTIVE (status=$st)" >&2; exit 1; }
