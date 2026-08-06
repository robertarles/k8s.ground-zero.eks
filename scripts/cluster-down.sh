#!/usr/bin/env bash
# Destroy the emulated EKS cluster via Terraform (removes the k3s child
# container) and drop the repo-local kubeconfig. Safe when nothing is deployed.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"
set -a; . "$REPO/cluster/floci.env"; set +a

tf() { terraform -chdir="$REPO/cluster" "$@"; }

if [ -d "$REPO/cluster/.terraform" ]; then
  tf destroy -auto-approve -input=false \
    -var "cluster_name=$(cluster)" \
    -var "region=$(aws_region)" \
    -var "account_id=$(aws_account)" \
    -var "k8s_version=${KUBERNETES_VERSION:-1.29}" \
    -var "floci_endpoint=$(floci_endpoint)" || true
else
  echo "no terraform state; nothing to destroy"
fi
rm -f "$REPO/.kube/config" 2>/dev/null || true
