#!/usr/bin/env bash
set -euo pipefail

PORT=${1:-}

find_port() {
  local p
  for p in /dev/serial/by-id/usb-Flipper_Devices* /dev/ttyACM* /dev/ttyUSB*; do
    [ -e "$p" ] || continue
    case "$p" in
      *ttyUSB*)
        vid=$(udevadm info -q property -n "$p" 2>/dev/null | sed -n 's/^ID_VENDOR_ID=//p' || true)
        [ "$vid" = "303a" ] || [ "$vid" = "10c4" ] || continue
        ;;
    esac
    printf '%s\n' "$p"
    return 0
  done
  return 1
}

if [ -z "$PORT" ]; then
  PORT=$(find_port || true)
fi

if [ -z "$PORT" ]; then
  echo "Flipper not found on USB." >&2
  echo "Connect it, or check Main Menu -> Settings -> About." >&2
  exit 2
fi

if ! command -v stty >/dev/null 2>&1; then
  echo "stty not found" >&2
  exit 1
fi

stty -F "$PORT" 115200 raw -echo 2>/dev/null || true
exec 3<>"$PORT"
printf '\r\n' >&3
sleep 0.3
printf 'device_info\r\n' >&3
printf 'info\r\n' >&3
sleep 1
raw=$(timeout 2 cat <&3 2>/dev/null || true)
exec 3>&-

clean=$(printf '%s\n' "$raw" | tr -d '\r' | sed -E 's/\x1B\[[0-9;?]*[a-zA-Z]//g' | sed '/^[[:space:]]*$/d')
printf '%s\n' "$clean"
tag=$(printf '%s\n' "$clean" | grep -oE 'mntm-[0-9]+|unlshd-[0-9]+|RM[0-9A-Za-z.-]+|XT[0-9A-Za-z.-]+' | head -n 1 || true)
if [ -n "$tag" ]; then
  printf '\nTAG=%s\n' "$tag"
else
  printf '\nTAG=unknown\n'
fi
