#!/usr/bin/env bash
# Check for the tools needed to run the lab (docker, docker-compose, aws,
# kubectl, the pinned Floci image) and offer to install anything missing.
# Each install touches the host, not just the repo, so every step asks for
# approval first.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"
[ -f "$REPO/cluster/floci.env" ] && set -a && . "$REPO/cluster/floci.env" && set +a

confirm() {
  local reply
  read -r -p "$1 [y/N] " reply < /dev/tty
  [[ "$reply" =~ ^[Yy]$ ]]
}

# Install a Homebrew formula for a command, asking first.
install_brew() {
  local cmd="$1" formula="$2"
  if have_cmd "$cmd"; then
    echo "ok: $cmd"
    return
  fi
  if confirm "install '$formula' via Homebrew (provides '$cmd')?"; then
    brew install "$formula"
  else
    echo "skipped: $cmd (required to run the lab)" >&2
  fi
}

# docker: Colima runs the daemon, the docker formula gives the CLI this lab
# shells out to (floci-up.sh, cluster-up.sh).
if have_cmd docker; then
  echo "ok: docker"
elif confirm "install 'colima' + 'docker' via Homebrew?"; then
  brew install colima docker
  echo "installed — start the daemon once with: colima start"
else
  echo "skipped: docker (required to run the lab)" >&2
fi

# docker compose: a separate plugin from the docker CLI itself — floci-up.sh
# shells out to `docker compose ...`, not the legacy `docker-compose` binary.
if ! have_cmd docker; then
  echo "skipped: docker-compose (docker not installed yet)" >&2
elif docker compose version >/dev/null 2>&1; then
  echo "ok: docker-compose"
elif confirm "install 'docker-compose' via Homebrew (provides the 'docker compose' plugin)?"; then
  brew install docker-compose
  # Homebrew's formula doesn't wire itself in as a CLI plugin — symlink it so
  # `docker compose` (not just `docker-compose`) finds it.
  mkdir -p ~/.docker/cli-plugins
  ln -sfn "$(brew --prefix)/opt/docker-compose/bin/docker-compose" ~/.docker/cli-plugins/docker-compose
else
  echo "skipped: docker-compose (required to run the lab)" >&2
fi

install_brew aws awscli
install_brew kubectl kubectl

# floci: not a CLI this lab calls — cluster/floci-compose.yaml pulls the pinned
# image directly (see cluster/floci.env). "Installing" it means pre-pulling.
if ! have_cmd docker; then
  echo "skipped: floci image (docker not installed yet)" >&2
elif ! docker info >/dev/null 2>&1; then
  echo "skipped: floci image (docker daemon not reachable — start Colima: 'colima start')" >&2
elif [ -z "${FLOCI_IMAGE:-}" ]; then
  echo "skipped: floci image (FLOCI_IMAGE not set — is cluster/floci.env present?)" >&2
elif docker image inspect "$FLOCI_IMAGE" >/dev/null 2>&1; then
  echo "ok: floci image ($FLOCI_IMAGE)"
elif confirm "pull the pinned Floci image ($FLOCI_IMAGE)?"; then
  docker pull "$FLOCI_IMAGE"
else
  echo "skipped: floci image (required to run the lab)" >&2
fi
