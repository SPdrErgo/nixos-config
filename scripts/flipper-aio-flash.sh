#!/usr/bin/env bash
set -euo pipefail

PORT=""
YES=0
HERE=$(cd "$(dirname "$0")" && pwd)
AIO_DEFAULT="$HOME/flipper-pack/XFW-0053_02022024/aio"
AIO_DIR=${AIO_DIR:-$AIO_DEFAULT}
BASE="https://raw.githubusercontent.com/SecureTechware/3in1-AIO-Expansion-Board-FlipperZero/main/firmware/latest"

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'USAGE'
flipper-aio-flash - flash the ESP32-S2 Marauder firmware on the 3-in-1 AIO V1.4 board.

The AIO board is flashed separately from the Flipper:
  1. switch the board to the middle position;
  2. hold the BT/BOOT button and connect the board's USB-C to the PC;
  3. run: flipper-aio-flash --yes

Usage:
  flipper-aio-flash [--port /dev/ttyACMx] [--yes]
  flipper-aio-flash --list

Options:
  --port PATH   serial port of the AIO ESP32 (auto-detected by default)
  --yes         actually flash (without it, only prints the plan)
  --list        list candidate ESP32 serial ports
  --help        this help
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --port) shift; [ $# -gt 0 ] || die "--port needs a value"; PORT=$1 ;;
    --yes) YES=1 ;;
    --list)
      for p in /dev/ttyACM* /dev/ttyUSB*; do
        [ -e "$p" ] || continue
        vid=$(udevadm info -q property -n "$p" 2>/dev/null | sed -n 's/^ID_VENDOR_ID=//p' || true)
        echo "$p vid=${vid:-?}"
      done
      exit 0
      ;;
    --help | -h) usage; exit 0 ;;
    *) die "unknown argument: $1 (try --help)" ;;
  esac
  shift
done

find_port() {
  local p vid
  for p in /dev/ttyACM* /dev/ttyUSB*; do
    [ -e "$p" ] || continue
    vid=$(udevadm info -q property -n "$p" 2>/dev/null | sed -n 's/^ID_VENDOR_ID=//p' || true)
    case "$vid" in
      303a | 10c4) printf '%s\n' "$p"; return 0 ;;
    esac
  done
  return 1
}

if [ -z "$PORT" ]; then
  PORT=$(find_port || true)
fi
[ -n "$PORT" ] || die "AIO ESP32 not found. Put the board in bootloader mode and connect USB-C."

if [ ! -w "$PORT" ]; then
  warn "no write access to $PORT"
  warn "add your user to dialout / apply the uaccess udev rule, then replug:"
  warn "  rebuild  (or sudo usermod -aG dialout $USER && re-login)"
  die "cannot open $PORT"
fi

command -v esptool >/dev/null 2>&1 || die "esptool not found"
[ -d "$AIO_DIR" ] || mkdir -p "$AIO_DIR"
for f in boot_app0.bin esp32_marauder.ino.bootloader.bin esp32_marauder.ino.partitions.bin esp32_marauder_v0_13_8_20240219_flipper.bin; do
  if [ ! -s "$AIO_DIR/$f" ]; then
    say "downloading $f"
    curl -fL --retry 10 -o "$AIO_DIR/$f" "$BASE/$f"
  fi
done

say "port: $PORT"
say "chip: ESP32-S2"
say "files: $AIO_DIR"
say "addresses: 0x1000 bootloader, 0x8000 partitions, 0xe000 boot_app0, 0x10000 app"
say ""
say "Before flashing: toggle switch middle, hold BT/BOOT, plug USB-C. Green LED on."
say "After flashing: set the mode switch: red=2.4GHz/NRF24, green=WiFi/Marauder, blue=CC1101."

if [ "$YES" -ne 1 ]; then
  say ""
  say "dry run; add --yes to flash."
  exit 0
fi

if command -v esptool >/dev/null 2>&1; then
  ESPTOOL=esptool
elif command -v esptool.py >/dev/null 2>&1; then
  ESPTOOL=esptool.py
else
  die "esptool command not found"
fi

"$ESPTOOL" --chip esp32s2 --port "$PORT" --baud 460800 \
  write_flash --flash_size detect \
  0x1000 "$AIO_DIR/esp32_marauder.ino.bootloader.bin" \
  0x8000 "$AIO_DIR/esp32_marauder.ino.partitions.bin" \
  0xe000 "$AIO_DIR/boot_app0.bin" \
  0x10000 "$AIO_DIR/esp32_marauder_v0_13_8_20240219_flipper.bin"

say "done. Unplug/replug the board and use apps/WiFi/esp32_wifi_marauder.fap."
