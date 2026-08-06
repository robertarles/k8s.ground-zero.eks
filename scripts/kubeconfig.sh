#!/usr/bin/env bash
# Write a repo-local kubeconfig (./.kube/config) for the emulated EKS cluster.
# The kubeconfig's exec credential plugin (`aws eks get-token`) needs the Floci
# endpoint + creds at kubectl-runtime; we embed them into the exec block so a
# bare `kubectl --kubeconfig ./.kube/config ...` works without extra env.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"
set -a; . "$REPO/cluster/floci.env"; set +a

export AWS_ENDPOINT_URL="$(floci_endpoint)"
export AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

KCFG="$REPO/.kube/config"
mkdir -p "$(dirname "$KCFG")"
aws eks update-kubeconfig --name "$(cluster)" --kubeconfig "$KCFG" >/dev/null
echo "wrote $KCFG (context $(kube_context))"

# Embed endpoint + creds into the exec block so the token plugin works stand-alone.
python3 - "$KCFG" "$AWS_ENDPOINT_URL" "$AWS_DEFAULT_REGION" \
         "$AWS_ACCESS_KEY_ID" "$AWS_SECRET_ACCESS_KEY" <<'PY' || \
  echo "note: could not embed env (pyyaml missing); use 'eval \"\$(make aws-env)\"' before kubectl" >&2
import sys
try:
    import yaml
except ImportError:
    sys.exit(2)
path, ep, region, akid, asak = sys.argv[1:6]
with open(path) as f:
    cfg = yaml.safe_load(f)
want = {"AWS_ENDPOINT_URL": ep, "AWS_DEFAULT_REGION": region,
        "AWS_ACCESS_KEY_ID": akid, "AWS_SECRET_ACCESS_KEY": asak}
for u in cfg.get("users", []):
    ex = u.get("user", {}).get("exec")
    if not ex:
        continue
    env = {e["name"]: e for e in ex.get("env") or []}
    for k, v in want.items():
        env[k] = {"name": k, "value": v}
    ex["env"] = list(env.values())
with open(path, "w") as f:
    yaml.safe_dump(cfg, f, default_flow_style=False)
PY
