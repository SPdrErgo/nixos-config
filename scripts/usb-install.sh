#!/usr/bin/env bash
set -euo pipefail

USER_NAME=${USER:-$(id -un)}
OFFICE_PROFILE=${OFFICE_PROFILE:-$HOME/.local/state/nix/profiles/office}
OFFICE_DATA=${OFFICE_DATA:-$HOME/.local/share/office}
OFFICE_BIN=${OFFICE_BIN:-$HOME/.local/bin}
OFFICE_APPS=$OFFICE_DATA/apps
INSTALLED=$OFFICE_DATA/installed.tsv
REMOTE_CACHE=office/cache
MANIFEST=office/packages.tsv

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

nixx() { nix --extra-experimental-features "nix-command flakes" "$@"; }

usage() {
  cat <<'EOF'
usb-install - install programs from a USB stick without internet

Usage:
  usb-install scan [mount]                 show what is on the stick
  usb-install prepare <mount> [pkg ...]    build packages + copy closures to the stick
                                           (needs internet; run on any Nix machine)
  usb-install install [mount]              import + install from the stick (offline)
  usb-install list                         show installed USB apps
  usb-install help                         this help

Examples:
  usb-install prepare /run/media/$USER/STICK nixpkgs#hello nixpkgs#htop nixpkgs#python3
  usb-install install /run/media/$USER/STICK

Portable programs:
  Drop *.AppImage, *.tar.gz, *.tar.xz, *.tar.zst or plain executables
  into <STICK>/office/apps/ and run `usb-install install <STICK>`.
  Portable apps are copied to ~/.local/share/office/apps and linked
  into ~/.local/bin.

Nix packages are added to the profile
  ~/.local/state/nix/profiles/office
so they do not fight with home-manager. The NixOS config adds that
directory (and ~/.local/bin) to PATH via home.sessionPath.

The USB cache is unsigned by design. Only use sticks you prepared
yourself or trust.
EOF
}

find_candidates() {
  local base path
  local -A seen=()
  for base in "/run/media/$USER_NAME" "/media/$USER_NAME" "/media" "/mnt"; do
    [ -d "$base" ] || continue
    for path in "$base"/*; do
      [ -d "$path" ] || continue
      if [ -d "$path/office" ] && [ -z "${seen[$path]:-}" ]; then
        seen[$path]=1
        printf '%s\n' "$path"
      fi
    done
  done
}

pick_mount() {
  local arg=${1:-}
  if [ -n "$arg" ]; then
    [ -d "$arg" ] || die "not a directory: $arg"
    printf '%s\n' "${arg%/}"
    return
  fi
  local list
  list=$(find_candidates)
  [ -n "$list" ] || die "no USB stick with office/ found; pass the mount path"
  printf '%s\n' "$list" | head -n 1
}

link_desktop_dir() {
  local dir=$1
  local file
  [ -d "$dir" ] || return 0
  mkdir -p "$HOME/.local/share/applications"
  for file in "$dir"/*.desktop; do
    [ -e "$file" ] || continue
    ln -sfn "$file" "$HOME/.local/share/applications/office-$(basename "$file")"
  done
}

write_desktop() {
  local name=$1
  local exec_path=$2
  mkdir -p "$HOME/.local/share/applications"
  cat > "$HOME/.local/share/applications/office-$name.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$name
Comment=Installed from USB by usb-install
Exec="$exec_path"
Terminal=false
Categories=Utility;
EOF
}

link_bin_dir() {
  local dir=$1
  local file
  [ -d "$dir" ] || return 0
  for file in "$dir"/*; do
    [ -e "$file" ] || continue
    [ -d "$file" ] && continue
    ln -sfn "$file" "$OFFICE_BIN/$(basename "$file")"
  done
}

link_store_path() {
  local path=$1
  link_bin_dir "$path/bin"
  link_desktop_dir "$path/share/applications"
}

link_app_root() {
  local root=$1
  local stem=$2
  if [ -d "$root/bin" ]; then
    link_bin_dir "$root/bin"
  elif [ -x "$root/AppRun" ]; then
    ln -sfn "$root/AppRun" "$OFFICE_BIN/$stem"
  fi
  link_desktop_dir "$root/share/applications"
  link_desktop_dir "$root"
}

install_appimage() {
  local src=$1
  local name=$2
  local stem=$3
  local dest=$OFFICE_APPS/$stem
  mkdir -p "$dest"
  cp -f "$src" "$dest/$name"
  chmod +x "$dest/$name"
  ln -sfn "$dest/$name" "$OFFICE_BIN/$stem"
  write_desktop "$stem" "$dest/$name"
  printf 'app\t%s\t%s\n' "$stem" "$dest/$name" >> "$INSTALLED"
  say "app: $stem"
}

install_portable_file() {
  local src=$1
  local name=$2
  local stem=${name%.*}
  [ -n "$stem" ] || stem=$name
  local dest=$OFFICE_APPS/$stem
  mkdir -p "$dest"
  cp -f "$src" "$dest/$name"
  chmod +x "$dest/$name"
  ln -sfn "$dest/$name" "$OFFICE_BIN/$stem"
  write_desktop "$stem" "$dest/$name"
  printf 'app\t%s\t%s\n' "$stem" "$dest/$name" >> "$INSTALLED"
  say "app: $stem"
}

install_portable_dir() {
  local src=$1
  local name=$2
  local dest=$OFFICE_APPS/$name
  mkdir -p "$dest"
  cp -a "$src/." "$dest/"
  link_app_root "$dest" "$name"
  printf 'app\t%s\t%s\n' "$name" "$dest" >> "$INSTALLED"
  say "app: $name"
}

install_tarball() {
  local src=$1
  local name=$2
  local stem
  stem=$(printf '%s' "$name" | sed -E 's/\.(tar\.(gz|xz|bz2|zst)|tgz|txz|tbz2|tzst)$//')
  [ -n "$stem" ] || stem=$name
  local dest=$OFFICE_APPS/$stem
  local root=$dest
  mkdir -p "$dest"
  say "extracting $name"
  tar -xf "$src" -C "$dest"
  local top
  mapfile -t top < <(find "$dest" -mindepth 1 -maxdepth 1 -printf '%f\n')
  if [ -d "$dest/bin" ]; then
    root=$dest
  elif [ "${#top[@]}" -eq 1 ] && [ -d "$dest/${top[0]}" ]; then
    root=$dest/${top[0]}
  fi
  link_app_root "$root" "$stem"
  printf 'app\t%s\t%s\n' "$stem" "$root" >> "$INSTALLED"
  say "app: $stem"
}

install_portables() {
  local mount=$1
  local dir=$mount/office/apps
  local path name lower found=0
  [ -d "$dir" ] || return 0
  mkdir -p "$OFFICE_APPS" "$OFFICE_BIN" "$HOME/.local/share/applications"
  while IFS= read -r -d '' path; do
    name=$(basename "$path")
    lower=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
    found=1
    case "$lower" in
      *.appimage)
        install_appimage "$path" "$name" "${name%.*}"
        ;;
      *.tar.gz|*.tgz|*.tar.xz|*.txz|*.tar.bz2|*.tbz2|*.tar.zst|*.tzst)
        install_tarball "$path" "$name"
        ;;
      *.deb|*.rpm)
        warn "skipping $name: use an AppImage or a Nix package instead"
        ;;
      *)
        if [ -d "$path" ]; then
          install_portable_dir "$path" "$name"
        elif [ -x "$path" ]; then
          install_portable_file "$path" "$name"
        else
          warn "skipping $name: not executable"
        fi
        ;;
    esac
  done < <(find "$dir" -mindepth 1 -maxdepth 1 -print0)
  [ "$found" = 1 ] || say "no portable apps on this stick"
}

cmd_scan() {
  local mount
  mount=$(pick_mount "${1:-}")
  say "device: $mount"
  if [ -f "$mount/$MANIFEST" ]; then
    say "nix packages:"
    awk -F'\t' 'NF >= 2 { printf "  %-20s %s\n", $1, $2 }' "$mount/$MANIFEST"
  else
    say "nix packages: (none)"
  fi
  if [ -d "$mount/office/apps" ]; then
    say "portable apps:"
    local found=0 path
    while IFS= read -r -d '' path; do
      say "  $(basename "$path")"
      found=1
    done < <(find "$mount/office/apps" -mindepth 1 -maxdepth 1 -print0)
    [ "$found" = 1 ] || say "  (none)"
  else
    say "portable apps: (none)"
  fi
  if [ -d "$mount/$REMOTE_CACHE" ]; then
    say "nix cache: yes"
  else
    say "nix cache: no"
  fi
}

cmd_prepare() {
  local mount=${1:-}
  [ -n "$mount" ] || die "usage: usb-install prepare <mount> [installable...]"
  shift || true
  [ -d "$mount" ] || die "not a directory: $mount"
  local office=$mount/office
  local cache=$mount/$REMOTE_CACHE
  local manifest=$office/packages.tsv
  mkdir -p "$office/apps" "$cache"
  touch "$manifest"
  local self=${USB_INSTALL_SELF:-$0}
  if [ -f "$self" ]; then
    install -m 0755 "$self" "$office/usb-install"
  fi
  cat > "$office/README.txt" <<'EOF'
OFFLINE APPS
============

Nix packages (closure cache):

  usb-install prepare <this-stick> nixpkgs#hello nixpkgs#htop
  usb-install install <this-stick>

Portable apps:

  copy *.AppImage, *.tar.gz, *.tar.xz, *.tar.zst or plain
  executables into office/apps/

Then on the offline machine:

  usb-install install <this-stick>

The cache is unsigned. Only use sticks you trust.
EOF
  if [ "$#" -eq 0 ]; then
    say "created $office"
    say "drop portable apps into $office/apps/ or pass package names to prepare"
    return
  fi
  command -v nix >/dev/null 2>&1 || die "nix not found"
  local arg outputs out name
  for arg in "$@"; do
    if [ -e "$arg" ] && [ "${arg#/nix/store/}" != "$arg" ]; then
      outputs=$arg
    else
      if ! outputs=$(nixx build --no-link --print-out-paths "$arg"); then
        die "cannot build $arg"
      fi
    fi
    while IFS= read -r out; do
      [ -n "$out" ] || continue
      name=$(basename "$out")
      name=${name#*-}
      say "copying $name"
      nixx copy --to "file://$cache" "$out"
      printf '%s\t%s\n' "$name" "$out" >> "$manifest"
    done <<< "$outputs"
  done
  sort -u -t$'\t' -k2,2 -o "$manifest" "$manifest"
  say "done: $manifest"
  say "offline install: usb-install install $mount"
}

cmd_install() {
  command -v nix >/dev/null 2>&1 || die "nix not found"
  local mount
  mount=$(pick_mount "${1:-}")
  local office=$mount/office
  local cache=$mount/$REMOTE_CACHE
  local manifest=$office/packages.tsv
  [ -d "$office" ] || die "no office/ directory on $mount (run prepare first)"
  mkdir -p "$OFFICE_BIN" "$OFFICE_APPS" "$HOME/.local/share/applications" "$(dirname "$OFFICE_PROFILE")"
  touch "$INSTALLED"
  if [ -f "$manifest" ] && [ -s "$manifest" ]; then
    say "installing Nix packages from $mount"
    local name path
    while IFS=$'\t' read -r name path; do
      [ -n "${path:-}" ] || continue
      if ! nixx path-info "$path" >/dev/null 2>&1; then
        if [ -d "$cache" ]; then
          say "importing $name"
          if ! nixx copy --from "file://$cache" --no-check-sigs "$path"; then
            warn "could not import $name"
            continue
          fi
        else
          warn "missing cache for $name"
          continue
        fi
      fi
      say "adding $name to $OFFICE_PROFILE"
      if nixx profile add --offline --profile "$OFFICE_PROFILE" "$path"; then
        printf 'nix\t%s\n' "$path" >> "$INSTALLED"
      else
        warn "profile add failed for $name; linking binaries directly"
        link_store_path "$path"
        printf 'linked\t%s\n' "$path" >> "$INSTALLED"
      fi
    done < "$manifest"
    link_desktop_dir "$OFFICE_PROFILE/share/applications"
  else
    say "no Nix packages on this stick"
  fi
  install_portables "$mount"
  sort -u -o "$INSTALLED" "$INSTALLED" || true
  say ""
  say "installed:"
  say "  nix profile : $OFFICE_PROFILE/bin"
  say "  portable bin: $OFFICE_BIN"
  say "  desktop     : $HOME/.local/share/applications"
  case ":$PATH:" in
    *":$OFFICE_BIN:"*) ;;
    *) say "note: add $OFFICE_BIN to PATH (rebuild applies home.sessionPath)" ;;
  esac
  case ":$PATH:" in
    *":$OFFICE_PROFILE/bin:"*) ;;
    *) say "note: add $OFFICE_PROFILE/bin to PATH (rebuild applies home.sessionPath)" ;;
  esac
}

cmd_list() {
  if [ -f "$INSTALLED" ] && [ -s "$INSTALLED" ]; then
    say "installed from USB:"
    awk -F'\t' '{ printf "  %-7s %s\n", $1, $2 }' "$INSTALLED"
  else
    say "nothing installed from USB yet"
  fi
  say "profile: $OFFICE_PROFILE"
  if command -v nix >/dev/null 2>&1; then
    nixx profile list --profile "$OFFICE_PROFILE" 2>/dev/null || true
  fi
}

case "${1:-help}" in
  scan) shift || true; cmd_scan "${1:-}" ;;
  prepare) shift || true; cmd_prepare "$@" ;;
  install) shift || true; cmd_install "${1:-}" ;;
  list) cmd_list ;;
  help|-h|--help|"") usage ;;
  *) die "unknown command: $1 (try: usb-install help)" ;;
esac
