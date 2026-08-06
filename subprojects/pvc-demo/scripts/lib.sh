#!/usr/bin/env bash
# Pure helpers for the pvc-demo subproject. Side-effect free, unit-tested.
_PVC_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../scripts/lib.sh
source "$_PVC_LIB_DIR/../../../scripts/lib.sh"

pvc_ns()   { printf '%s' "${NS:-pvc-demo}"; }
pvc_name() { printf '%s' "${PVC:-demo-data}"; }
# k3s ships the local-path provisioner as the default StorageClass. This is NOT
# EBS/CSI — it is node-local hostPath-style storage. See the subproject README.
storage_class() { printf '%s' "${STORAGE_CLASS:-local-path}"; }
