#!/usr/bin/env bash
# Prove the in-cluster pull: run a pod from the AWS-native ECR ref and assert its
# pulled digest matches the digest pushed from the host.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBP="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$HERE/../../../.kube/config"

ns="$(ecr_ns)"; native="$(ecr_native_ref)"; pod="ecr-verify"
kubectl get namespace "$ns" >/dev/null 2>&1 || kubectl create namespace "$ns" >/dev/null
kubectl -n "$ns" delete pod "$pod" --ignore-not-found >/dev/null 2>&1

kubectl -n "$ns" run "$pod" --image="$native" --restart=Never --command -- sleep 3600 >/dev/null
echo "pulling $native in-cluster..."
kubectl -n "$ns" wait --for=condition=Ready pod/"$pod" --timeout=90s

incluster="$(kubectl -n "$ns" get pod "$pod" -o jsonpath='{.status.containerStatuses[0].imageID}' | sed 's/.*@//')"
pushed="$(cat "$SUBP/.build/pushed-digest" 2>/dev/null || true)"
echo "pushed(host)   : ${pushed:-<none>}"
echo "pulled(cluster): $incluster"

if [ -n "$pushed" ] && [ "$pushed" = "$incluster" ]; then
  echo "MATCH — image pushed from host was pulled in-cluster, digest matching"
else
  echo "MISMATCH (or no recorded push digest)" >&2; exit 1
fi
