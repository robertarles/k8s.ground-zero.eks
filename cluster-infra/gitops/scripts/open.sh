#!/usr/bin/env bash
# Open the ArgoCD UI (exposed via the ALB, not port-forward) in the default
# browser. Checks reachability first and fails closed with an actionable
# checklist instead of opening a tab to a dead connection.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"

url="http://127.0.0.1:$(gitops_argocd_http_listen)/"

if ! curl -sf -o /dev/null -m5 "$url"; then
  cat >&2 <<EOF
ArgoCD UI not reachable yet at $url

Checklist:
  1. Cluster substrate up?         make -C $ROOT cluster-up
  2. Gitea + ArgoCD installed?     make up
  3. ALB route reconciled?         make expose  (or: make -C ../elbv2 apply)
  4. Current state:                make status

If those all look fine, the argocd-server pod may still be rolling out —
'make status' shows pod state; give it a minute and retry.
EOF
  exit 1
fi

pw="$(kubectl -n "$(gitops_argocd_ns)" get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)"
echo "Opening $url"
echo "login: admin / ${pw:-<argocd-initial-admin-secret not found — was it rotated/deleted?>}"
open "$url" 2>/dev/null || echo "no 'open' command found on this system — visit: $url"
