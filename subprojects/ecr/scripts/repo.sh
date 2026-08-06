#!/usr/bin/env bash
# Create the ECR repository (idempotent).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"
set -a; . "$HERE/../../../cluster/floci.env"; set +a
export AWS_ENDPOINT_URL="$(floci_endpoint)" AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

repo="$(ecr_repo)"
if aws ecr describe-repositories --repository-names "$repo" >/dev/null 2>&1; then
  echo "ECR repository '$repo' already exists"
else
  aws ecr create-repository --repository-name "$repo" \
    --query 'repository.repositoryUri' --output text
fi
