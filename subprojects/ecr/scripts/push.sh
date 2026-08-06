#!/usr/bin/env bash
# Log in to ECR and push $(IMAGE) as <repo>:<tag>. Records the pushed registry
# digest to .build/pushed-digest for the verify step.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBP="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$HERE/../../../cluster/floci.env"; set +a
export AWS_ENDPOINT_URL="$(floci_endpoint)" AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

IMAGE="${IMAGE:-busybox:1.36}"
native="$(ecr_native_ref)"
push_ref="$(ecr_push_ref)"

# The AWS-native login flow — works regardless of which host we push to.
aws ecr get-login-password | docker login --username AWS --password-stdin "$(ecr_registry_host)" >/dev/null
echo "logged in to $(ecr_registry_host)"

docker image inspect "$IMAGE" >/dev/null 2>&1 || docker pull "$IMAGE"

# Push to whichever host docker will accept over HTTP: the native ECR host if it
# has been trusted (make trust), else localhost (same registry:2 store).
if docker info 2>/dev/null | grep -q "$(ecr_registry_host)"; then
  target="$native"
else
  target="$push_ref"
  echo "note: pushing via $push_ref (run 'make trust' to push to $native directly)"
fi

docker tag "$IMAGE" "$target"
# Capture the digest the REGISTRY stored (the `<tag>: digest: sha256:...` line),
# not docker's local multi-arch index digest — that is what the cluster pulls.
push_out="$(docker push "$target" 2>&1)"
printf '%s\n' "$push_out"
digest="$(printf '%s\n' "$push_out" | sed -nE 's/.*digest: (sha256:[0-9a-f]+).*/\1/p' | head -1)"

mkdir -p "$SUBP/.build"
printf '%s' "$digest" > "$SUBP/.build/pushed-digest"
echo "pushed $target  (registry digest $digest)"
echo "manifests should reference: $native"
