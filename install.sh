#!/usr/bin/env bash
# Strato installer, for any new Ubuntu machine (OVH, AWS, Hetzner, a box at home):
#
#   curl -fsSL https://raw.githubusercontent.com/veevardhan/strato-public/main/install.sh | sudo bash
#
# This starter holds no key and no Strato code. It asks for the Strato key you were given (a GitHub token that can only
# download Strato), downloads Strato's real installer with it from Strato's private package, and runs it. That
# installer asks for the domain and a host name, then installs Strato with HTTPS, backups and automatic updates.
# Without a valid key nothing is downloaded or installed.
#
# Without questions:
#   curl -fsSL .../install.sh | sudo STRATO_PULL_TOKEN=ghp_... bash -s -- --domain strato.example.com --host-name acme --yes
#
# Source: deploy/install/public-install.sh in the Strato repository; the public repository strato-public carries a
# copy as install.sh. The real installer is deploy/install/strato-new-host.sh, inside the image.
set -euo pipefail

IMAGE=${STRATO_UPDATE_IMAGE:-ghcr.io/veevardhan/strato:main}
PULL_USER=${STRATO_PULL_USER:-veevardhan}
REGISTRY=${IMAGE%%/*}
INSTALLER=/app/host/deploy/install/strato-new-host.sh

die() { printf 'strato-install: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "run it with sudo:  curl -fsSL https://raw.githubusercontent.com/veevardhan/strato-public/main/install.sh | sudo bash"
[ "$(uname -s)" = Linux ] && command -v apt-get >/dev/null || die "Strato installs on Ubuntu"
[ "$(uname -m)" = x86_64 ] || die "this machine is $(uname -m); Strato needs x86_64 (the IB Gateway is x64 only)"

echo "Strato installer"
if [ -z "${STRATO_PULL_TOKEN:-}" ]; then
  [ -r /dev/tty ] || die "no terminal to ask for the Strato key; set STRATO_PULL_TOKEN"
  read -r -s -p "Strato key (starts with ghp_): " STRATO_PULL_TOKEN < /dev/tty; echo
fi
STRATO_PULL_TOKEN=$(tr -d '[:space:]' <<< "$STRATO_PULL_TOKEN")
grep -Eq '^ghp_[A-Za-z0-9]{36}$' <<< "$STRATO_PULL_TOKEN" || die "that is not a Strato key (ghp_ and 36 letters and digits)"

if ! command -v docker >/dev/null; then
  echo "== Docker"
  DEBIAN_FRONTEND=noninteractive apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker.io >/dev/null
fi
systemctl enable --now docker >/dev/null 2>&1 || true

echo "== the Strato installer"
WORK=$(mktemp -d /tmp/strato-install.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
# The key goes on stdin into a throwaway docker config, never onto a command line
printf '%s\n' "$STRATO_PULL_TOKEN" | DOCKER_CONFIG="$WORK/dc" docker login "$REGISTRY" -u "$PULL_USER" --password-stdin >/dev/null 2>&1 \
  || die "this Strato key was refused (deleted, expired, or not the key you were given)"
DOCKER_CONFIG="$WORK/dc" docker pull --quiet "$IMAGE" >/dev/null || die "could not download Strato ($IMAGE)"
DOCKER_CONFIG="$WORK/dc" docker logout "$REGISTRY" >/dev/null 2>&1 || true
rm -rf "$WORK/dc"
docker run --rm --entrypoint cat "$IMAGE" "$INSTALLER" > "$WORK/strato-new-host.sh" 2>/dev/null && [ -s "$WORK/strato-new-host.sh" ] \
  || die "this Strato version carries no installer"

export STRATO_PULL_TOKEN STRATO_UPDATE_IMAGE="$IMAGE" STRATO_PULL_USER="$PULL_USER"
bash "$WORK/strato-new-host.sh" "$@"
