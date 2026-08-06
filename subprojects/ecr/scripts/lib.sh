#!/usr/bin/env bash
# Pure helpers for the ECR subproject. Side-effect free, unit-tested. Reuses the
# repo-root lib for the generic identity/endpoint helpers.
_ECR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_ECR_LIB_DIR/../../../scripts/lib.sh"

ecr_repo() { printf '%s' "${REPO:-notes-graph}"; }
ecr_tag()  { printf '%s' "${TAG:-dev}"; }
ecr_ns()   { printf '%s' "${NS:-ecr-demo}"; }

# AWS-native image reference (what manifests use; the in-cluster containerd
# mirror resolves it to the registry). e.g. <acct>.dkr.ecr.<region>.localhost:5100/<repo>:<tag>
ecr_native_ref() { printf '%s/%s:%s' "$(ecr_registry_host)" "$(ecr_repo)" "$(ecr_tag)"; }

# Host push reference. Docker will not do HTTP to the ECR DNS host without
# explicit trust (real ECR is HTTPS), but `localhost:<port>` hits the same
# registry:2 store via docker's localhost exemption. `make trust` enables the
# native-ref push instead.
ecr_push_ref() { printf 'localhost:%s/%s:%s' "$(ecr_port)" "$(ecr_repo)" "$(ecr_tag)"; }
