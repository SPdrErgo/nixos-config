#!/usr/bin/env bash
set -euo pipefail

SELF_DIR=$(cd "$(dirname "$0")" && pwd)
CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/flipper-pack
FW_TAG=""
SD=""
OUT=${HOME}/flipper-pack
DO_APPS=1
DO_IR=1
DO_SUB=1
DO_AIO=1
FLASH=0
YES=0
FORCE=0

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'USAGE'
flipper-setup - install SD resources for the exact firmware on your Flipper.

Usage:
  flipper-setup [options]

Firmware:
  --fw-tag TAG     exact release tag, e.g. XFW-0053_02022024, mntm-012,
                   unlshd-095. If omitted, the tag is read from the latest
                   qFlipper log or from the USB serial CLI.
  --detect         only print the detected firmware tag and exit.
  --list           list Xtreme/Momentum/Unleashed release tags.

Target:
  --sd PATH        mounted Flipper SD card root (default: staging directory).
  --out PATH       staging directory (default: ~/flipper-pack).

Content:
  --no-apps        do not install firmware-matched apps/resources
  --no-ir          do not install the full IR database
  --no-subghz      do not install the Full Flipper Database Sub-GHz pack
  --no-aio         do not stage the AIO Board ESP32 firmware

Safety:
  --flash          flash the matching firmware.dfu with qFlipper-cli
                   (requires the Flipper connected and qFlipper closed)
  --yes            confirm firmware flashing
  --force          ignore a tag mismatch between device and --fw-tag

Apps are always taken from the release that matches the firmware tag, so
they are built for the correct API version. IR/Sub-GHz .ir/.sub files are
firmware-independent.
USAGE
}

detect_tag() {
  local log line tag p
  for log in $(ls -t "$HOME/.local/share/qFlipper"/*.txt 2>/dev/null | head -3); do
    line=$(grep -E '\[DEV\] Version:' "$log" 2>/dev/null | tail -1 || true)
    [ -n "$line" ] || continue
    tag=$(printf '%s\n' "$line" | grep -oE 'XFW-[0-9]+[A-Za-z0-9._-]*|mntm-[0-9]+|unlshd-[0-9]+|RM[0-9A-Za-z._-]+' | head -1 || true)
    if [ -n "$tag" ]; then
      printf '%s\n' "$tag"
      return 0
    fi
  done
  if [ -x "$SELF_DIR/flipper-info.sh" ]; then
    tag=$("$SELF_DIR/flipper-info.sh" 2>/dev/null | sed -n 's/^TAG=//p' | head -1 || true)
    if [ -n "$tag" ] && [ "$tag" != "unknown" ]; then
      printf '%s\n' "$tag"
      return 0
    fi
  fi
  return 1
}

resolve_xtreme() {
  local short=$1
  curl -fsSL "https://api.github.com/repos/Flipper-XFW/Xtreme-Firmware/releases?per_page=100" 2>/dev/null \
    | grep '"tag_name"' | sed -E 's/.*"tag_name": "([^"]+)".*/\1/' \
    | grep -E "^${short}(_|$)" | head -1 || true
}

while [ $# -gt 0 ]; do
  case "$1" in
    --fw-tag | --tag) shift; [ $# -gt 0 ] || die "$1 needs a value"; FW_TAG=$1 ;;
    --sd) shift; [ $# -gt 0 ] || die "$1 needs a value"; SD=$1 ;;
    --out) shift; [ $# -gt 0 ] || die "$1 needs a value"; OUT=$1 ;;
    --no-apps) DO_APPS=0 ;;
    --no-ir) DO_IR=0 ;;
    --no-subghz) DO_SUB=0 ;;
    --no-aio) DO_AIO=0 ;;
    --flash) FLASH=1 ;;
    --yes) YES=1 ;;
    --force) FORCE=1 ;;
    --detect)
      tag=$(detect_tag || true)
      [ -n "$tag" ] || die "firmware tag not detected"
      say "$tag"
      exit 0
      ;;
    --list)
      say "Xtreme:"
      curl -fsSL "https://api.github.com/repos/Flipper-XFW/Xtreme-Firmware/releases?per_page=10" \
        | grep '"tag_name"' | sed -E 's/.*"tag_name": "([^"]+)".*/  \1/'
      say "Momentum:"
      curl -fsSL "https://api.github.com/repos/Next-Flip/Momentum-Firmware/releases?per_page=10" \
        | grep '"tag_name"' | sed -E 's/.*"tag_name": "([^"]+)".*/  \1/'
      say "Unleashed:"
      curl -fsSL "https://api.github.com/repos/DarkFlippers/unleashed-firmware/releases?per_page=10" \
        | grep '"tag_name"' | sed -E 's/.*"tag_name": "([^"]+)".*/  \1/'
      exit 0
      ;;
    --help | -h) usage; exit 0 ;;
    *) die "unknown argument: $1 (try --help)" ;;
  esac
  shift
done

command -v curl >/dev/null 2>&1 || die "curl not found"
mkdir -p "$CACHE"

if [ -z "$FW_TAG" ]; then
  detected=$(detect_tag || true)
  [ -n "$detected" ] || die "cannot detect firmware; pass --fw-tag (e.g. XFW-0053_02022024)"
  FW_TAG=$detected
fi

case "$FW_TAG" in
  XFW-[0-9]*)
    case "$FW_TAG" in
      *_*) ;;
      *) FW_TAG=$(resolve_xtreme "$FW_TAG") ;;
    esac
    ;;
esac
[ -n "$FW_TAG" ] || die "cannot resolve the full Xtreme release tag"

detected=$(detect_tag || true)
if [ -n "$detected" ] && [ "$FORCE" -ne 1 ]; then
  case "$FW_TAG" in
    "$detected"*) ;;
    *) die "device firmware '$detected' does not match --fw-tag '$FW_TAG' (use --force to override)" ;;
  esac
fi

case "$FW_TAG" in
  XFW-*) URL="https://github.com/Flipper-XFW/Xtreme-Firmware/releases/download/$FW_TAG/$FW_TAG.tgz" ;;
  mntm-*) URL="https://github.com/Next-Flip/Momentum-Firmware/releases/download/$FW_TAG/flipper-z-f7-update-$FW_TAG.tgz" ;;
  unlshd-*) URL="https://github.com/DarkFlippers/unleashed-firmware/releases/download/$FW_TAG/flipper-z-f7-update-$FW_TAG.tgz" ;;
  RM*) URL="https://github.com/RogueMaster/flipperzero-firmware-wPlugins/releases/download/$FW_TAG/$FW_TAG.tgz" ;;
  *) die "unsupported firmware tag: $FW_TAG (supported: XFW-*, mntm-*, unlshd-*, RM*)" ;;
esac

DEST=${SD:-$OUT/$FW_TAG}
if [ -n "$SD" ]; then
  [ -d "$SD" ] || die "SD path does not exist: $SD"
  if [ ! -d "$SD/apps" ] && [ "$FORCE" -ne 1 ]; then
    die "$SD does not look like a Flipper SD card (no apps/); use --force if this is a fresh card"
  fi
fi
mkdir -p "$DEST"

say "firmware: $FW_TAG"
say "target:   $DEST"

if [ "$DO_APPS" -eq 1 ]; then
  pack="$CACHE/$FW_TAG.tgz"
  if [ ! -s "$pack" ]; then
    say "downloading $FW_TAG resources..."
    curl -fL --retry 20 --retry-delay 5 -o "$pack.part" "$URL"
    mv -f "$pack.part" "$pack"
  fi
  work="$CACHE/extract-$FW_TAG"
  if [ ! -d "$work" ]; then
    mkdir -p "$work"
    tar -xzf "$pack" -C "$work"
  fi
  res=$(find "$work" -maxdepth 2 -type f \( -name 'resources.tar' -o -name 'resources.tar.gz' \) | head -1 || true)
  if [ -n "$res" ]; then
    say "installing firmware-matched resources..."
    case "$res" in
      *.tar.gz) tar -xzf "$res" -C "$DEST" --no-same-owner ;;
      *) tar -xf "$res" -C "$DEST" --no-same-owner ;;
    esac 2>/dev/null || true
  else
    say "no extractable resources.tar in this release; copying the update package"
    mkdir -p "$DEST/update"
    cp -f "$pack" "$DEST/update/"
    warn "run Settings -> Update from SD card on the Flipper to install resources"
  fi
  dfu=$(find "$work" -maxdepth 2 -type f -name 'firmware.dfu' | head -1 || true)
  if [ -n "$dfu" ]; then
    mkdir -p "$DEST/firmware"
    cp -f "$dfu" "$DEST/firmware/"
    if [ "$FLASH" -eq 1 ]; then
      [ "$YES" -eq 1 ] || die "refusing to flash without --yes"
      command -v qFlipper-cli >/dev/null 2>&1 || die "qFlipper-cli not found"
      if pgrep -x qFlipper >/dev/null 2>&1; then
        die "close qFlipper before flashing"
      fi
      say "flashing $dfu ..."
      qFlipper-cli firmware "$dfu"
    fi
  fi
fi

if [ "$DO_IR" -eq 1 ]; then
  irdb="$CACHE/irdb.tar.gz"
  if [ ! -s "$irdb" ] || ! tar -tzf "$irdb" >/dev/null 2>&1; then
    say "downloading IR database (this can take a while)..."
    for url in \
      "https://ghfast.top/https://github.com/Lucaslhm/Flipper-IRDB/archive/refs/heads/main.tar.gz" \
      "https://gh-proxy.com/https://github.com/Lucaslhm/Flipper-IRDB/archive/refs/heads/main.tar.gz" \
      "https://codeload.github.com/Lucaslhm/Flipper-IRDB/tar.gz/refs/heads/main"; do
      if curl -fL --retry 5 --retry-delay 3 -o "$irdb.part" "$url" && tar -tzf "$irdb.part" >/dev/null 2>&1; then
        mv -f "$irdb.part" "$irdb"
        break
      fi
    done
  fi
  if tar -tzf "$irdb" >/dev/null 2>&1; then
    tmp="$CACHE/irdb"
    rm -rf "$tmp"; mkdir -p "$tmp"
    tar -xzf "$irdb" -C "$tmp"
    src=$(find "$tmp" -maxdepth 1 -mindepth 1 -type d | head -1)
    mkdir -p "$DEST/infrared"
    cp -a "$src/." "$DEST/infrared/"
    say "IR database: $(find "$DEST/infrared" -name '*.ir' | wc -l) files"
  else
    warn "IR database download is incomplete; rerun when the network is better"
  fi
fi

if [ "$DO_SUB" -eq 1 ]; then
  db="$CACHE/full-db.tar.gz"
  if [ ! -s "$db" ] || ! tar -tzf "$db" >/dev/null 2>&1; then
    say "downloading Sub-GHz database (this can take a while)..."
    for url in \
      "https://ghfast.top/https://github.com/DefinetlyNotAI/Full_Flipper_Database/archive/refs/heads/main.tar.gz" \
      "https://gh-proxy.com/https://github.com/DefinetlyNotAI/Full_Flipper_Database/archive/refs/heads/main.tar.gz" \
      "https://github.com/DefinetlyNotAI/Full_Flipper_Database/archive/refs/heads/main.tar.gz"; do
      if curl -fL --retry 5 --retry-delay 3 -o "$db.part" "$url" && tar -tzf "$db.part" >/dev/null 2>&1; then
        mv -f "$db.part" "$db"
        break
      fi
    done
  fi
  if tar -tzf "$db" >/dev/null 2>&1; then
    tmp="$CACHE/full-db"
    rm -rf "$tmp"; mkdir -p "$tmp"
    tar -xzf "$db" -C "$tmp" --wildcards '*/Flipper_Root_Folder/subghz/*' 2>/dev/null || true
    src=$(find "$tmp" -type d -path '*/Flipper_Root_Folder/subghz' | head -1)
    if [ -n "$src" ]; then
      mkdir -p "$DEST/subghz/FullDB"
      cp -a "$src/." "$DEST/subghz/FullDB/"
      say "Sub-GHz database: $(find "$DEST/subghz/FullDB" -name '*.sub' | wc -l) files"
    else
      warn "Sub-GHz database archive did not contain Flipper_Root_Folder/subghz"
    fi
  else
    warn "Sub-GHz database download is incomplete; rerun when the network is better"
  fi
fi

if [ "$DO_AIO" -eq 1 ]; then
  aio="$DEST/aio"
  mkdir -p "$aio"
  base="https://raw.githubusercontent.com/SecureTechware/3in1-AIO-Expansion-Board-FlipperZero/main/firmware/latest"
  for f in boot_app0.bin esp32_marauder.ino.bootloader.bin esp32_marauder.ino.partitions.bin esp32_marauder_v0_13_8_20240219_flipper.bin; do
    [ -s "$aio/$f" ] || curl -fL --retry 10 -o "$aio/$f" "$base/$f"
  done
  say "AIO board ESP32 firmware staged in $aio"
fi

say ""
say "done: $DEST"
if [ -z "$SD" ]; then
  say "copy the CONTENTS of this directory to the root of the Flipper SD card."
  say "then on the Flipper: Settings -> About should show $FW_TAG"
fi
say "AIO board: run flipper-aio-flash --yes with the board in bootloader mode."
say "Legal: only capture/replay signals you are authorized to use."
