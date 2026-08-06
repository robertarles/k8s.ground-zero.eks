#!/usr/bin/env bash
# Create (idempotently) the emulated EKS cluster via Terraform and wait for
# ACTIVE. Terraform is the source of truth for the cluster (PLAN §4); pins live
# in cluster/floci.env and are threaded in as -var overrides.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"
set -a; . "$REPO/cluster/floci.env"; set +a

require_cmds terraform || { echo "install terraform (see mise.toml)" >&2; exit 1; }

tf() { terraform -chdir="$REPO/cluster" "$@"; }

tf init -input=false >/dev/null
tf apply -auto-approve -input=false \
  -var "cluster_name=$(cluster)" \
  -var "region=$(aws_region)" \
  -var "account_id=$(aws_account)" \
  -var "k8s_version=${KUBERNETES_VERSION:-1.29}" \
  -var "floci_endpoint=$(floci_endpoint)"

echo "cluster '$(cluster)' status: $(tf output -raw cluster_status 2>/dev/null || echo unknown)"
