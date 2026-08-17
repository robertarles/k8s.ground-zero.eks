#!/usr/bin/env bash
# Destroy the emulated EKS cluster via Terraform (removes the k3s child
# container) and drop the repo-local kubeconfig. Safe when nothing is deployed.
#
# Deliberately does NOT touch the ECR registry child container or Floci
# itself — both are separate from "the cluster" (see the notes this script
# prints below). Keeping that boundary explicit is the point: Floci is the
# emulator service the cluster runs on, not a cluster in its own right, and
# tearing the cluster down should not silently take the substrate with it.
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

# Report on (but don't touch) Floci-managed resources this script doesn't
# own: the ECR registry child container, and Floci itself. Both are
# separate from "the cluster" and outlive it on purpose.
ecr_name="$(ecr_container)"
if docker inspect "$ecr_name" >/dev/null 2>&1; then
  cat <<EOF

Note: the Floci ECR registry container ('$ecr_name') is still up.
cluster-down only removes the emulated EKS cluster -- ECR is a separate
Floci-managed child container, untouched by this teardown.
You might want to keep it: it holds any images already pushed there (e.g.
via 'make -C subprojects/ecr push'), so a future cluster-up + ECR use won't
need to re-push them.
To remove it: docker rm -f $ecr_name
EOF
fi

floci_name="$(floci_container)"
if docker inspect "$floci_name" >/dev/null 2>&1; then
  cat <<EOF

Note: Floci itself ('$floci_name') is still running. cluster-down only
removes the emulated EKS cluster it hosts -- Floci is the underlying AWS
emulator service the cluster runs on, not a cluster in its own right, and
this script deliberately never touches it.
You might want to keep it running: other subprojects/tooling depend on
Floci being up, and it's slower to restart than to leave running.
To stop it: make floci-down  (add 'ARGS=--purge' to also drop its
persistent state volume, e.g. 'make floci-down ARGS=--purge')
EOF
fi
