#!/usr/bin/env bash
set -euo pipefail

REPO=${REPO:-/etc/nixos}
OUTPUT=${OUTPUT:-/etc/nixos/pycharm-src.tar.gz}
MAX_TIME=${MAX_TIME:-1800}
VERSION=${VERSION:-}
HASH=${HASH:-}
LOCAL=""
EXTRA=()

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
pycharm-fetch - ping mirrors, download the fastest PyCharm, verify its hash.

Usage:
  pycharm-fetch [--url URL]... [--local FILE] [--output FILE]
  pycharm-fetch --version 2026.2.4 --hash sha256-...

Environment:
  PYCHARM_MIRRORS   space-separated extra mirror URLs
  HTTPS_PROXY       proxy for download.jetbrains.com (works around HTTP 451)
  MAX_TIME          download timeout in seconds (default: 1800)

Examples:
  pycharm-fetch
  HTTPS_PROXY=http://127.0.0.1:8080 pycharm-fetch
  pycharm-fetch --local ~/Downloads/pycharm-2026.2.4.tar.gz
  PYCHARM_MIRRORS="https://my.mirror/python/pycharm-2026.2.4.tar.gz" pycharm-fetch

After a successful download:
  profiles.dev.pycharm = "full";
  profiles.dev.pycharmSrc = /etc/nixos/pycharm-src.tar.gz;
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --url)
      shift
      [ $# -gt 0 ] || die "--url needs a value"
      EXTRA+=("$1")
      ;;
    --local)
      shift
      [ $# -gt 0 ] || die "--local needs a value"
      LOCAL=$1
      ;;
    --output)
      shift
      [ $# -gt 0 ] || die "--output needs a value"
      OUTPUT=$1
      ;;
    --version)
      shift
      [ $# -gt 0 ] || die "--version needs a value"
      VERSION=$1
      ;;
    --hash)
      shift
      [ $# -gt 0 ] || die "--hash needs a value"
      HASH=$1
      ;;
    --help | -h)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1 (try --help)"
      ;;
  esac
  shift
done

command -v nix >/dev/null 2>&1 || die "nix not found"
command -v curl >/dev/null 2>&1 || die "curl not found"

eval_expr() {
  nix eval --raw --impure --expr "let f = builtins.getFlake \"path:$REPO\"; p = f.inputs.nixpkgs.legacyPackages.x86_64-linux; in $1"
}

if [ -z "$VERSION" ]; then
  VERSION=$(eval_expr "p.jetbrains.pycharm.version" 2>/dev/null) || die "cannot read the PyCharm version from $REPO"
fi
if [ -z "$HASH" ]; then
  HASH=$(eval_expr "p.jetbrains.pycharm.src.outputHash" 2>/dev/null) || die "cannot read the PyCharm hash from $REPO"
fi
[ -n "$VERSION" ] || die "empty PyCharm version"
[ -n "$HASH" ] || die "empty expected hash"

verify() {
  local file=$1
  local actual
  actual=$(nix hash file --type sha256 --sri "$file")
  [ "$actual" = "$HASH" ]
}

if [ -n "$LOCAL" ]; then
  [ -f "$LOCAL" ] || die "not a file: $LOCAL"
  if ! verify "$LOCAL"; then
    die "hash mismatch for $LOCAL (expected $HASH)"
  fi
  mkdir -p "$(dirname "$OUTPUT")"
  cp -f "$LOCAL" "$OUTPUT"
  chmod 600 "$OUTPUT"
  say "verified: $OUTPUT"
  exit 0
fi

mirrors=()
if [ -n "${PYCHARM_MIRRORS:-}" ]; then
  read -r -a extra_mirrors <<< "$PYCHARM_MIRRORS"
  mirrors+=("${extra_mirrors[@]}")
fi
if [ "${#EXTRA[@]}" -gt 0 ]; then
  mirrors+=("${EXTRA[@]}")
fi
mirrors+=(
  "https://download.jetbrains.com/python/pycharm-${VERSION}.tar.gz"
  "https://download-cdn.jetbrains.com/python/pycharm-${VERSION}.tar.gz"
  "https://mirrors.huaweicloud.com/jetbrains/python/pycharm-${VERSION}.tar.gz"
)

say "probing mirrors for pycharm-$VERSION..."
ranked=()
for url in "${mirrors[@]}"; do
  meta=$(curl -sS -L -I --connect-timeout 5 --max-time 10 -o /dev/null -w '%{http_code}\t%{time_total}\t%{content_type}' "$url" 2>/dev/null) || continue
  IFS=$'\t' read -r code time ctype <<< "$meta"
  case "$code" in
    200 | 206) ;;
    *)
      warn "skip ($code): $url"
      continue
      ;;
  esac
  case "$ctype" in
    *text/html*)
      warn "skip (html): $url"
      continue
      ;;
  esac
  ranked+=("$time	$url")
  say "  ok ${time}s  $url"
done

if [ "${#ranked[@]}" -eq 0 ]; then
  warn "no reachable mirror with the PyCharm tarball"
  say ""
  say "JetBrains returns HTTP 451 in some regions; the known public mirrors do not serve this file."
  say "Use a proxy/VPN and retry:"
  say "  HTTPS_PROXY=http://127.0.0.1:8080 pycharm-fetch"
  say "Or download pycharm-$VERSION.tar.gz manually and run:"
  say "  pycharm-fetch --local /path/to/pycharm-$VERSION.tar.gz"
  say ""
  say "The default profiles.dev.pycharm = \"oss\" does not need this download."
  exit 1
fi

mapfile -t ordered < <(printf '%s\n' "${ranked[@]}" | sort -n | cut -f2-)
mkdir -p "$(dirname "$OUTPUT")"
tmp=$(mktemp "${OUTPUT}.part.XXXXXX")
trap 'rm -f "$tmp"' EXIT

for url in "${ordered[@]}"; do
  say "downloading fastest available: $url"
  if ! curl -fL --connect-timeout 10 --max-time "$MAX_TIME" --retry 2 --retry-delay 2 -o "$tmp" "$url"; then
    warn "download failed: $url"
    rm -f "$tmp"
    continue
  fi
  if verify "$tmp"; then
    mv -f "$tmp" "$OUTPUT"
    chmod 600 "$OUTPUT"
    trap - EXIT
    say "verified: $OUTPUT"
    say ""
    say "enable it with:"
    say '  profiles.dev.pycharm = "full";'
    say "  profiles.dev.pycharmSrc = $OUTPUT;"
    exit 0
  fi
  warn "hash mismatch from $url; trying next"
  rm -f "$tmp"
done

die "no mirror produced the expected tarball"
