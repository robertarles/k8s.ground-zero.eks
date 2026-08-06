#!/usr/bin/env bash
# Delete the emulated EKS cluster (removes the k3s child container) and the
# repo-local kubeconfig. Safe when nothing is deployed.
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
  echo "deleting cluster '$name'..."
  aws eks delete-cluster --name "$name" >/dev/null || true
else
  echo "cluster '$name' not present"
fi
rm -f "$REPO/.kube/config" 2>/dev/null || true
