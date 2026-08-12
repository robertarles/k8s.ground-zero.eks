#!/usr/bin/env bash
# Write a repo-local kubeconfig (./.kube/config) for the emulated EKS cluster.
# The kubeconfig's exec credential plugin (`aws eks get-token`) needs Floci's
# endpoint + creds at kubectl-runtime. Rather than embedding raw env vars into
# the exec block (fragile: needed python3+pyyaml, silently no-op'd without
# it — `env: null` in the committed-looking output, breaking any consumer
# that isn't an `eval "$(make aws-env)"` shell), we bake in `--profile
# <name>` instead: `aws eks update-kubeconfig --profile` adds it to the exec
# plugin's own args, and that profile (aws-profile.sh; region + endpoint_url
# + fake creds) makes token generation fully self-contained — works for
# kubectl in any shell AND for non-shell consumers (GUI apps, menubar
# clients, cron) that exec the plugin with no inherited environment at all.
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

# Ensure the profile the exec plugin will reference actually exists — cheap
# and idempotent (aws configure set), safe to run every time.
"$HERE/aws-profile.sh" >/dev/null

KCFG="$REPO/.kube/config"
mkdir -p "$(dirname "$KCFG")"
aws eks update-kubeconfig --name "$(cluster)" --profile "$(aws_profile_name)" --kubeconfig "$KCFG" >/dev/null
echo "wrote $KCFG (context $(kube_context), exec plugin uses profile '$(aws_profile_name)')"
