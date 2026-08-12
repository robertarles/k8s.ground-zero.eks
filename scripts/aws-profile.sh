#!/usr/bin/env bash
# Configure a dedicated AWS CLI profile pointed at Floci's emulated endpoint.
# Uses `aws configure set`, which adds/updates only this profile's section in
# ~/.aws/credentials and ~/.aws/config — it never rewrites the file, so it
# cannot touch any other profile (e.g. real corporate AWS credentials already
# there). Self-contained: the profile carries its own endpoint_url, so
# `aws --profile <name> ...` works with no env vars or `make aws-env` needed.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$ROOT/cluster/floci.env"; set +a

profile="$(aws_profile_name)"
require_cmds aws || exit 1

aws configure set aws_access_key_id "${AWS_ACCESS_KEY_ID:-test}" --profile "$profile"
aws configure set aws_secret_access_key "${AWS_SECRET_ACCESS_KEY:-test}" --profile "$profile"
aws configure set region "$(aws_region)" --profile "$profile"
aws configure set endpoint_url "$(floci_endpoint)" --profile "$profile"

echo "configured AWS CLI profile '$profile' -> $(floci_endpoint)"
echo "use: aws --profile $profile ...   or   export AWS_PROFILE=$profile"
