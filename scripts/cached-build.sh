#!/usr/bin/env bash
# Build the system with binary caches enabled explicitly.
# Useful before the first `nixos-rebuild switch`, when /etc/nix/nix.conf
# doesn't yet contain the substituters from configuration.nix.
set -euo pipefail
cd "$(dirname "$0")/.."

SUBS=$(bash scripts/nix-caches.sh 2>/dev/null || true)
KEYS=$(bash scripts/nix-caches.sh --keys 2>/dev/null || true)
if [ -z "$SUBS" ]; then
  SUBS="https://cache.nixos.org"
fi
if [ -z "$KEYS" ]; then
  echo "error: cannot read cache keys" >&2
  exit 1
fi

exec nix build --no-link --print-out-paths \
  --option substituters "$SUBS" \
  --option trusted-public-keys "$KEYS" \
  --option connect-timeout 15 \
  --option download-attempts 3 \
  "path:$PWD#nixosConfigurations.nixos.config.system.build.toplevel"
