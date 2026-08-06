#!/usr/bin/env bash
# Tear down the ECR demo: delete the verify pod/namespace and the repository.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"
set -a; . "$HERE/../../../cluster/floci.env"; set +a
export AWS_ENDPOINT_URL="$(floci_endpoint)" AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export KUBECONFIG="$HERE/../../../.kube/config"

kubectl delete namespace "$(ecr_ns)" --ignore-not-found >/dev/null 2>&1 || true
aws ecr delete-repository --repository-name "$(ecr_repo)" --force >/dev/null 2>&1 \
  && echo "deleted ECR repository '$(ecr_repo)'" || echo "repository '$(ecr_repo)' not present"
