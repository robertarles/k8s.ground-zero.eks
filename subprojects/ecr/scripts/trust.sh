#!/usr/bin/env bash
# OPTIONAL, DISRUPTIVE: teach the host Docker (Colima) to allow HTTP to the ECR
# DNS host, so `docker push <acct>.dkr.ecr.<region>.localhost:5100/...` works
# directly (the fully AWS-native flow). Real ECR is HTTPS; this is the local
# analog of trusting the registry. Restarts the Docker daemon.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/lib.sh"
host="$(ecr_registry_host)"

command -v colima >/dev/null || { echo "colima not found; add '$host' to your Docker insecure-registries manually" >&2; exit 1; }

cat <<EOF
This will add '$host' to Colima's Docker insecure-registries and RESTART Docker.
Any running containers (including Floci and the cluster) will stop.

Run manually to proceed:
  colima ssh -- sudo sh -c 'mkdir -p /etc/docker; \\
    (jq --arg r "$host" ".\"insecure-registries\" = ((.[\"insecure-registries\"]//[]) + [\$r] | unique)" /etc/docker/daemon.json 2>/dev/null \\
      || echo "{\"insecure-registries\":[\"$host\"]}") > /tmp/d.json && mv /tmp/d.json /etc/docker/daemon.json'
  colima restart

Then re-run 'make cluster-up' and 'make push'.
EOF
