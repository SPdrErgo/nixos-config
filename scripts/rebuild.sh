#!/usr/bin/env bash
# Rebuild this machine from /etc/nixos.
#
# Before the build we ping the binary caches and give Nix the fastest one
# first. Nix still falls back to the next cache if a package is missing or a
# download stalls, but the common case starts from the fastest mirror.
#
# `path:` is required: /etc/nixos is a git checkout, but
# hardware-configuration.nix and user-local.nix are gitignored, and a plain
# git flake reference would leave them out of the build.
#
#   sudo /etc/nixos/scripts/rebuild.sh
set -euo pipefail

DEST=${DEST:-/etc/nixos}
SUBS=$(bash "$DEST/scripts/nix-caches.sh" 2>/dev/null || true)
KEYS=$(bash "$DEST/scripts/nix-caches.sh" --keys 2>/dev/null || true)

if [ -z "$SUBS" ]; then
  SUBS="https://cache.nixos.org"
fi
if [ -z "$KEYS" ]; then
  echo "error: cannot read trusted cache keys from $DEST/scripts/nix-caches.sh" >&2
  exit 1
fi

exec nixos-rebuild switch --flake "path:$DEST#nixos" \
  --option substituters "$SUBS" \
  --option trusted-public-keys "$KEYS" \
  --option connect-timeout 10 \
  --option stalled-download-timeout 30 \
  --option download-attempts 3 \
  "$@"
