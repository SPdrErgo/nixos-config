#!/usr/bin/env bash
# Print the Nix binary caches that answer right now (space separated).
#
# Nix already falls back to the next substituter when one is down, but a dead
# first mirror can stall downloads for a long time. Used by the installers and
# by cached-build.sh; safe to run anywhere with curl.
#
#   ./scripts/nix-caches.sh          # reachable caches, fastest first
#   ./scripts/nix-caches.sh --all    # the full list, in priority order
#   ./scripts/nix-caches.sh --keys   # trusted public keys for these caches
set -u

KEYS="cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= niri.cachix.org-1:Wv0OmO7PsuocRKzfDoJ3mulSl7Z6oezYhGhR+3W2964= noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4= winapps.cachix.org-1:HI82jWrXZsQRar/PChgIx1unmuEsiQMQq+zt05CD36g="

CACHES=(
  "https://mirror.yandex.ru/nixos"
  "https://cache.nixos.org"
  "https://niri.cachix.org"
  "https://noctalia.cachix.org"
  "https://winapps.cachix.org"
  "https://mirror.sjtu.edu.cn/nix-channels/store"
)

if [ "${1:-}" = "--all" ]; then
  printf '%s\n' "${CACHES[*]}"
  exit 0
fi

if [ "${1:-}" = "--keys" ]; then
  printf '%s\n' "$KEYS"
  exit 0
fi

reachable=()
for url in "${CACHES[@]}"; do
  latency=$(curl -fsS --connect-timeout 4 --max-time 8 -o /dev/null -w '%{time_total}' "$url/nix-cache-info" 2>/dev/null) || continue
  reachable+=("$latency $url")
done

if [ "${#reachable[@]}" -eq 0 ]; then
  # Nothing answered: let Nix try everything and report a normal error.
  printf '%s\n' "${CACHES[*]}"
else
  # Fastest cache first: the installers pass this list to Nix as substituters.
  printf '%s\n' "${reachable[@]}" | sort -n | cut -d' ' -f2-
fi
