{
  description = "NixOS 26.05 reference config (niri + home-manager)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia/cachix";
    };

    zen-browser.url = "github:0xc000022070/zen-browser-flake";

    nix-security-box = {
      url = "github:fabaff/nix-security-box";
      flake = false;
    };

    winapps = {
      url = "github:winapps-org/winapps";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      winapps,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # The installers write ./user-local.nix (gitignored) with the chosen
      # name; the tracked ./user.nix stays untouched so `git pull` is clean.
      username =
        if builtins.pathExists ./user-local.nix then
          (import ./user-local.nix).username
        else
          (import ./user.nix).username;

      # Colour theme. `theme <name>` writes ./theme-local.nix (gitignored).
      themeName =
        if builtins.pathExists ./theme-local.nix then
          (import ./theme-local.nix).name
        else
          "catppuccin-mocha";
      themes = import ./themes.nix;
      theme = themes.${themeName} or (throw "Unknown theme '${themeName}' (see themes.nix)");

      repoUrl = "https://github.com/SPdrErgo/nixos-config";

      # Commit this flake was fetched at (empty for local path / dirty trees).
      srcRev = self.rev or "";

      # cache.nixos.org has to stay in this list: `--option trusted-public-keys`
      # replaces the defaults, it does not extend them.
      cacheKeys = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= niri.cachix.org-1:Wv0OmO7PsuocRKzfDoJ3mulSl7Z6oezYhGhR+3W2964= noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4= winapps.cachix.org-1:HI82jWrXZsQRar/PChgIx1unmuEsiQMQq+zt05CD36g=";

      # Shared by both installers: copy the flake source into $1 and turn it
      # into a git checkout of repoUrl, so the installed system can be updated
      # with `git pull`. Machine-specific files are written by the caller.
      syncConfig = ''
        sync_config() {
          local dest="$1"
          if [ ! -f "$SRC/flake.nix" ]; then
            echo "Internal error: flake source not found at '$SRC'." >&2
            return 1
          fi
          export GIT_TERMINAL_PROMPT=0
          rm -rf "$dest"
          mkdir -p "$dest"
          cp -a "$SRC/." "$dest"/
          chmod -R u+w "$dest"
          rm -rf "$dest/.git"
          git -C "$dest" init -q -b main
          git -C "$dest" remote add origin "${repoUrl}"
          git -C "$dest" config pull.rebase true
          if timeout 120 git -C "$dest" fetch -q origin main; then
            # Install exactly the revision this installer came from
            # (self.rev), not whatever main happens to point at now.
            # `update` can fast-forward to origin/main later.
            if [ -n "${srcRev}" ] && git -C "$dest" cat-file -e "${srcRev}^{commit}" 2>/dev/null; then
              git -C "$dest" reset --hard -q "${srcRev}"
              echo "installed pinned revision ${srcRev} (run 'update' to move to origin/main)"
            else
              git -C "$dest" reset --hard -q origin/main
            fi
            git -C "$dest" branch -q --set-upstream-to=origin/main main
          else
            echo "warning: could not reach ${repoUrl}" >&2
            echo "warning: files were installed from the local flake source." >&2
            echo "warning: later run: git -C $dest fetch origin && git -C $dest reset --hard origin/main" >&2
          fi
        }
      '';

      # Reads a password twice (no echo) and prints it on stdout. Prompts go to
      # stderr, so `VAR=$(read_password "Root password")` works.
      readPassword = ''
        read_password() {
          local prompt="$1" p1 p2
          while :; do
            read -r -s -p "$prompt: " p1
            echo >&2
            read -r -s -p "Repeat $prompt: " p2
            echo >&2
            if [ -z "$p1" ]; then
              echo "Password must not be empty." >&2
              continue
            fi
            if [ "$p1" = "$p2" ]; then
              printf '%s' "$p1"
              return 0
            fi
            echo "Passwords do not match." >&2
          done
        }
      '';

      # One-command installer for an existing NixOS (minimal or full):
      #   sudo nix --extra-experimental-features 'nix-command flakes' \
      #     run github:SPdrErgo/nixos-config#install
      installer = pkgs.writeShellScriptBin "nixos-config-install" ''
        export PATH="${
          pkgs.lib.makeBinPath [
            pkgs.coreutils
            pkgs.git
            pkgs.curl
          ]
        }:$PATH"
        set -euo pipefail

        SRC=${self}

        ${readPassword}

        ${syncConfig}

        if [ "''${EUID}" -ne 0 ]; then
          echo "Run as root:" >&2
          echo "  sudo nix --extra-experimental-features 'nix-command flakes' run github:SPdrErgo/nixos-config#install" >&2
          exit 1
        fi

        if [ ! -e /etc/NIXOS ]; then
          echo "Not a NixOS system (/etc/NIXOS missing)." >&2
          exit 1
        fi

        if [ ! -f /etc/nixos/hardware-configuration.nix ]; then
          echo "Missing /etc/nixos/hardware-configuration.nix." >&2
          echo "Generate it first:  sudo nixos-generate-config" >&2
          exit 1
        fi

        STAMP=$(date +%Y%m%d-%H%M%S)

        HW=$(mktemp)
        cp /etc/nixos/hardware-configuration.nix "$HW"

        OLD_USER=""
        if [ -f /etc/nixos/user-local.nix ]; then
          OLD_USER=$(sed -n 's/.*username *= *"\([^"]*\)".*/\1/p' /etc/nixos/user-local.nix | head -n 1)
        fi
        if [ -z "$OLD_USER" ] && [ -f /etc/nixos/user.nix ]; then
          OLD_USER=$(sed -n 's/.*username *= *"\([^"]*\)".*/\1/p' /etc/nixos/user.nix | head -n 1)
        fi

        cp -a /etc/nixos "/etc/nixos.bak-$STAMP"

        USER_NAME="nixos"
        if [ -n "$OLD_USER" ]; then
          USER_NAME="$OLD_USER"
        fi
        if [ -n "$(printenv SUDO_USER)" ]; then
          USER_NAME="$(printenv SUDO_USER)"
        fi
        read -r -p "Username [$USER_NAME]: " input
        if [ -n "$input" ]; then
          USER_NAME="$input"
        fi
        if ! printf '%s' "$USER_NAME" | grep -qE '^[a-z_][a-z0-9_-]*$' || [ "$USER_NAME" = root ]; then
          echo "Invalid username: $USER_NAME" >&2
          exit 1
        fi

        USER_PASS=$(read_password "Password for $USER_NAME")
        ROOT_PASS=""
        read -r -s -p "Root password (empty = keep current): " ROOT_PASS
        echo
        if [ -n "$ROOT_PASS" ]; then
          root2=""
          read -r -s -p "Repeat root password: " root2
          echo
          if [ "$ROOT_PASS" != "$root2" ]; then
            echo "Root passwords do not match." >&2
            exit 1
          fi
          unset root2
        fi

        sync_config /etc/nixos
        cp "$HW" /etc/nixos/hardware-configuration.nix
        printf '{ username = "%s"; }\n' "$USER_NAME" > /etc/nixos/user-local.nix
        chown -R "$USER_NAME":users /etc/nixos
        echo "kept existing /etc/nixos/hardware-configuration.nix"

        SUBS=$(bash "$SRC/scripts/nix-caches.sh" 2>/dev/null || true)
        if [ -z "$SUBS" ]; then
          SUBS="https://cache.nixos.org"
        fi

        export NIX_CONFIG="experimental-features = nix-command flakes"
        /run/current-system/sw/bin/nixos-rebuild switch --flake "path:/etc/nixos#nixos" \
          --option substituters "$SUBS" \
          --option trusted-public-keys "${cacheKeys}" \
          --option connect-timeout 15 \
          --option download-attempts 3

        # Keep the familiar ~/nixos-config path working for the `rebuild` alias.
        if [ -d "/home/$USER_NAME" ]; then
          if [ -e "/home/$USER_NAME/nixos-config" ] && [ ! -L "/home/$USER_NAME/nixos-config" ]; then
            mv "/home/$USER_NAME/nixos-config" "/home/$USER_NAME/nixos-config.bak-$STAMP"
          fi
          ln -sfn /etc/nixos "/home/$USER_NAME/nixos-config"
          chown -h "$USER_NAME":users "/home/$USER_NAME/nixos-config" || true
        fi

        {
          if [ -n "$ROOT_PASS" ]; then
            printf 'root:%s\n' "$ROOT_PASS"
          fi
          printf '%s:%s\n' "$USER_NAME" "$USER_PASS"
        } | ${pkgs.shadow}/bin/chpasswd
        unset ROOT_PASS USER_PASS
        echo "Passwords updated."

        echo "Done. /etc/nixos is a git checkout; update it with 'git -C /etc/nixos pull'."
      '';

      # Full install from the minimal ISO.
      #   sudo nix --extra-experimental-features 'nix-command flakes' \
      #     run github:SPdrErgo/nixos-config#install-iso -- /dev/vda
      # or, to keep the rest of the disk (dual boot):
      #     ... #install-iso -- /dev/nvme0n1p5
      # In partition mode the existing ESP is reused and only the chosen
      # partition is wiped.
      # DRY_RUN=1 prints the plan without touching anything.
      isoInstaller = pkgs.writeShellScriptBin "nixos-install-iso" ''
        export PATH="${
          pkgs.lib.makeBinPath [
            pkgs.coreutils
            pkgs.util-linux
            pkgs.parted
            pkgs.btrfs-progs
            pkgs.dosfstools
            pkgs.cryptsetup
            pkgs.git
            pkgs.curl
          ]
        }:$PATH"
        set -euo pipefail

        # Source tree of this flake in the Nix store.
        SRC=${self}

        ${readPassword}

        ${syncConfig}

        DRY_RUN="''${DRY_RUN:-0}"

        if [ "$(id -u)" -ne 0 ]; then
          echo "Run as root: sudo nix --extra-experimental-features 'nix-command flakes' run github:SPdrErgo/nixos-config#install-iso -- /dev/vda" >&2
          exit 1
        fi

        # configuration.nix installs GRUB in UEFI mode; it also needs UEFI.
        # Fail before the disk is wiped.
        if [ ! -d /sys/firmware/efi ]; then
          echo "Refusing: this ISO was booted in legacy BIOS mode, but the config installs GRUB for UEFI." >&2
          exit 1
        fi

        for tool in lsblk blkid readlink awk sed grep wipefs parted mkfs.fat mkfs.btrfs btrfs cryptsetup git curl timeout mktemp; do
          if ! command -v "$tool" >/dev/null 2>&1; then
            echo "Missing required tool: $tool" >&2
            exit 1
          fi
        done

        TARGET=""
        if [ "$#" -ge 1 ]; then
          TARGET="$1"
        fi
        if [ -z "$TARGET" ]; then
          echo "Block devices:" >&2
          lsblk -pno NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS >&2
          echo >&2
          echo "Usage: ... -- /dev/vda     (whole disk, will be erased)" >&2
          echo "       ... -- /dev/vda5    (one partition + existing ESP, rest untouched)" >&2
          read -r -p "Target disk or partition: " TARGET
        fi
        if [ ! -b "$TARGET" ]; then
          echo "Not a block device: $TARGET" >&2
          exit 1
        fi
        TARGET=$(readlink -f "$TARGET")

        MODE=""
        DISK="$TARGET"
        ESP_DEV=""
        ROOT_SRC=""
        ESP_TYPE_GUID="c12a7328-f81f-11d2-ba4b-00a0c93ec93b"

        TARGET_TYPE=$(lsblk -dno TYPE "$TARGET" 2>/dev/null || true)
        case "$TARGET_TYPE" in
          part)
            MODE=partition
            ROOT_SRC="$TARGET"
            PKNAME=$(lsblk -no PKNAME "$TARGET" | head -n 1)
            if [ -n "$PKNAME" ]; then
              DISK="/dev/$PKNAME"
            fi

            # Suggest the EFI System Partition by GPT partition type, not just
            # by "some vfat partition".
            ESP_HINT=$(lsblk -rno NAME,PARTTYPE "$DISK" | awk -v g="$ESP_TYPE_GUID" 'tolower($2) == g { print "/dev/" $1; exit }')
            if [ -n "$ESP_HINT" ]; then
              read -r -p "EFI system partition (NOT formatted) [$ESP_HINT]: " ans
              ESP_DEV=''${ans:-$ESP_HINT}
            else
              read -r -p "EFI system partition (ESP, FAT32, NOT formatted): " ESP_DEV
            fi

            if [ ! -b "$ESP_DEV" ]; then
              echo "Not a block device: $ESP_DEV" >&2
              exit 1
            fi
            ESP_DEV=$(readlink -f "$ESP_DEV")
            if [ "$ESP_DEV" = "$ROOT_SRC" ]; then
              echo "ESP and root partition must be different devices." >&2
              exit 1
            fi
            ESP_PARTTYPE=$(lsblk -dno PARTTYPE "$ESP_DEV" 2>/dev/null | tr 'A-Z' 'a-z' || true)
            if [ -n "$ESP_PARTTYPE" ] && [ "$ESP_PARTTYPE" != "$ESP_TYPE_GUID" ]; then
              echo "$ESP_DEV is not an EFI System Partition (GPT type: $ESP_PARTTYPE)." >&2
              echo "Expected GPT type: $ESP_TYPE_GUID." >&2
              exit 1
            fi
            ESP_TYPE=$(blkid -s TYPE -o value "$ESP_DEV" 2>/dev/null || true)
            if [ "$ESP_TYPE" != vfat ]; then
              echo "$ESP_DEV is not FAT32 (detected: ''${ESP_TYPE:-unknown})." >&2
              exit 1
            fi
            ESP_SIZE_MB=$(( $(lsblk -bno SIZE "$ESP_DEV") / 1024 / 1024 ))
            if [ "$ESP_SIZE_MB" -lt 300 ]; then
              echo "Warning: $ESP_DEV is only ''${ESP_SIZE_MB} MiB; kernels may not fit." >&2
            fi
            if [ -n "$(ls /sys/class/block/"$(basename "$ESP_DEV")"/holders 2>/dev/null)" ]; then
              echo "Refusing: $ESP_DEV is in use (holders present)." >&2
              exit 1
            fi
            ;;
          disk)
            MODE=disk
            case "$DISK" in
              *[0-9]) ESP_DEV="$DISK"p1; ROOT_SRC="$DISK"p2 ;;
              *) ESP_DEV="$DISK"1; ROOT_SRC="$DISK"2 ;;
            esac
            ;;
          *)
            echo "Refusing: cannot classify $TARGET as a disk or a partition (type: '$(printf '%s' "$TARGET_TYPE")')." >&2
            exit 1
            ;;
        esac

        if [ "$MODE" = partition ] && [ -n "$(ls /sys/class/block/"$(basename "$ROOT_SRC")"/holders 2>/dev/null)" ]; then
          echo "Refusing: $ROOT_SRC is in use (holders present, e.g. LVM/LUKS/dm)." >&2
          exit 1
        fi

        if [ "$DRY_RUN" != 1 ]; then
          umount -R /mnt 2>/dev/null || true
          if lsblk -no MOUNTPOINTS "$DISK" 2>/dev/null | grep -q '[^[:space:]]'; then
            echo "Refusing: something from $DISK is mounted (live medium?)." >&2
            exit 1
          fi
          if [ "$MODE" = partition ] && lsblk -no MOUNTPOINTS "$ROOT_SRC" 2>/dev/null | grep -q '[^[:space:]]'; then
            echo "Refusing: $ROOT_SRC is mounted." >&2
            exit 1
          fi
        else
          echo "DRY RUN: not unmounting /mnt and not checking mounts (nothing is changed)."
        fi

        if [ "$MODE" = disk ]; then
          echo "This will ERASE $DISK and install NixOS (new ESP + btrfs root)."
        else
          echo "Current layout of $DISK:"
          lsblk -o NAME,SIZE,FSTYPE,PARTTYPE,LABEL,MOUNTPOINTS "$DISK"
          echo
          echo "This will ERASE only $ROOT_SRC:"
          lsblk -no NAME,SIZE,FSTYPE,LABEL "$ROOT_SRC"
          echo "EFI partition $ESP_DEV will be reused as-is (Windows/other bootloaders kept):"
          lsblk -no NAME,SIZE,FSTYPE,PARTTYPE,LABEL "$ESP_DEV"
        fi

        if [ "$DRY_RUN" = 1 ]; then
          echo
          echo "DRY RUN - nothing will be changed. Planned actions:"
          if [ "$MODE" = disk ]; then
            echo "  wipefs -a $DISK"
            echo "  parted -s $DISK mklabel gpt"
            echo "  parted -s $DISK mkpart ESP fat32 1MiB 513MiB"
            echo "  parted -s $DISK set 1 esp on"
            echo "  parted -s $DISK mkpart root btrfs 513MiB 100%"
            echo "  mkfs.fat -F 32 -n NIXBOOT $ESP_DEV"
            echo "  mkfs.btrfs -f -L nixos $ROOT_SRC"
          else
            echo "  wipefs -a $ROOT_SRC            # only this partition"
            echo "  mkfs.btrfs -f -L nixos $ROOT_SRC"
            echo "  mount $ESP_DEV /mnt/boot       # ESP reused, not formatted"
            echo "  parted is NOT used, partition table untouched"
          fi
          echo "  (optional LUKS) + nixos-generate-config + nixos-install + chpasswd"
          exit 0
        fi

        read -r -p "Type YES to continue: " ans
        if [ "$ans" != YES ]; then
          echo "aborted"
          exit 1
        fi

        read -r -p "Encrypt the root partition with LUKS? [y/N]: " ans
        ENCRYPT=no
        case "$ans" in
          y | Y | yes | YES) ENCRYPT=yes ;;
        esac

        USER_NAME="nixos"
        read -r -p "Username [$USER_NAME]: " input
        if [ -n "$input" ]; then
          USER_NAME="$input"
        fi
        if ! printf '%s' "$USER_NAME" | grep -qE '^[a-z_][a-z0-9_-]*$' || [ "$USER_NAME" = root ]; then
          echo "Invalid username: $USER_NAME" >&2
          exit 1
        fi

        ROOT_PASS=$(read_password "Root password")
        USER_PASS=$(read_password "Password for $USER_NAME")

        ROOT_DEV="$ROOT_SRC"
        LUKS_NAME=""

        # On failure/exit: unmount and close LUKS, never leave stale mappings.
        cleanup() {
          umount -R /mnt 2>/dev/null || true
          if [ -n "''${LUKS_NAME:-}" ]; then
            cryptsetup close "$LUKS_NAME" 2>/dev/null || true
          fi
        }
        trap cleanup EXIT

        if [ "$MODE" = disk ]; then
          # Defense in depth: never run parted on a partition node, even if
          # the target somehow got misclassified above.
          if [ -e "/sys/class/block/$(basename "$DISK")/partition" ]; then
            echo "Refusing: $DISK is a partition, not a whole disk." >&2
            exit 1
          fi
          wipefs -a "$DISK" >/dev/null
          parted -s "$DISK" mklabel gpt
          parted -s "$DISK" mkpart ESP fat32 1MiB 513MiB
          parted -s "$DISK" set 1 esp on
          parted -s "$DISK" mkpart root btrfs 513MiB 100%
          udevadm settle
          mkfs.fat -F 32 -n NIXBOOT "$ESP_DEV"
        else
          echo "Wiping $ROOT_SRC ..."
          wipefs -a "$ROOT_SRC" >/dev/null
        fi

        if [ "$ENCRYPT" = yes ]; then
          while :; do
            read -r -s -p "LUKS passphrase: " luks1
            echo
            read -r -s -p "Repeat passphrase: " luks2
            echo
            if [ -z "$luks1" ]; then
              echo "Passphrase must not be empty." >&2
              continue
            fi
            if [ "$luks1" = "$luks2" ]; then
              break
            fi
            echo "Passphrases do not match." >&2
          done
          printf '%s' "$luks1" | cryptsetup luksFormat --type luks2 --batch-mode --label cryptroot --key-file - "$ROOT_SRC"
          # The LUKS UUID only exists after luksFormat.
          LUKS_NAME="luks-$(cryptsetup luksUUID "$ROOT_SRC")"
          printf '%s' "$luks1" | cryptsetup open --type luks2 --key-file - "$ROOT_SRC" "$LUKS_NAME"
          unset luks1 luks2
          ROOT_DEV="/dev/mapper/$LUKS_NAME"
          udevadm settle
          echo "LUKS enabled: $ROOT_DEV"
        fi

        mkfs.btrfs -f -L nixos "$ROOT_DEV"

        mount "$ROOT_DEV" /mnt
        btrfs subvolume create /mnt/@
        btrfs subvolume create /mnt/@home
        btrfs subvolume create /mnt/@nix
        umount /mnt

        opts="compress=zstd,noatime"
        mount -o "$opts,subvol=@" "$ROOT_DEV" /mnt
        mkdir -p /mnt/home /mnt/nix /mnt/boot
        mount -o "$opts,subvol=@home" "$ROOT_DEV" /mnt/home
        mount -o "$opts,subvol=@nix" "$ROOT_DEV" /mnt/nix
        mount "$ESP_DEV" /mnt/boot

        /run/current-system/sw/bin/nixos-generate-config --root /mnt
        HW=$(mktemp)
        cp /mnt/etc/nixos/hardware-configuration.nix "$HW"

        sync_config /mnt/etc/nixos
        cp "$HW" /mnt/etc/nixos/hardware-configuration.nix
        rm -f "$HW"
        printf '{ username = "%s"; }\n' "$USER_NAME" > /mnt/etc/nixos/user-local.nix

        # Minimal first install: configuration.nix disables the heavy profiles
        # while this marker exists. It is removed after nixos-install succeeds,
        # so the first `rebuild` downloads the full profile set.
        touch /mnt/etc/nixos/install-minimal.nix

        SUBS=$(bash "$SRC/scripts/nix-caches.sh" 2>/dev/null || true)
        if [ -z "$SUBS" ]; then
          SUBS="https://cache.nixos.org"
        fi
        echo "using substituters: $SUBS"

        export NIX_CONFIG="experimental-features = nix-command flakes"
        # `path:` keeps the gitignored hardware-configuration.nix in the build.
        /run/current-system/sw/bin/nixos-install --flake "path:/mnt/etc/nixos#nixos" \
          --no-root-password \
          --no-channel-copy \
          --option substituters "$SUBS" \
          --option trusted-public-keys "${cacheKeys}" \
          --option connect-timeout 15 \
          --option download-attempts 3

        # Minimal install finished: drop the marker so the next rebuild
        # installs the full profile set.
        rm -f /mnt/etc/nixos/install-minimal.nix

        /run/current-system/sw/bin/nixos-enter --root /mnt -c "chown -R $USER_NAME:users /etc/nixos; ln -sfn /etc/nixos /home/$USER_NAME/nixos-config; chown -h $USER_NAME:users /home/$USER_NAME/nixos-config"

        # Passwords go through stdin to chpasswd; nothing is written to disk.
        printf 'root:%s\n%s:%s\n' "$ROOT_PASS" "$USER_NAME" "$USER_PASS" \
          | /run/current-system/sw/bin/nixos-enter --root /mnt -c "chpasswd"
        unset ROOT_PASS USER_PASS

        umount -R /mnt
        if [ -n "$LUKS_NAME" ]; then
          cryptsetup close "$LUKS_NAME"
        fi
        echo "Installed. Remove the ISO and reboot."
      '';
    in
    {
      apps.${system} = {
        install = {
          type = "app";
          program = "${installer}/bin/nixos-config-install";
        };
        "install-iso" = {
          type = "app";
          program = "${isoInstaller}/bin/nixos-install-iso";
        };
      };

      # `nix fmt` / `nix fmt .` formats *.nix in this directory with nixfmt.
      # nixfmt-tree = treefmt + nixfmt, but its bundled config lives in the
      # store, so without an explicit root it would walk all of /nix/store.
      formatter.x86_64-linux =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
        pkgs.writeShellScriptBin "fmt" ''
          export TREEFMT_TREE_ROOT="$PWD"
          export TREEFMT_EXCLUDES="result"
          exec ${pkgs.nixfmt-tree}/bin/treefmt "$@"
        '';

      nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
        # Host platform normally comes from hardware-configuration.nix, which
        # is not in git; set it here so the flake also evaluates without it
        # (CI, fresh checkout).
        system = "x86_64-linux";
        specialArgs = {
          inherit
            inputs
            username
            theme
            themeName
            winapps
            ;
        };

        modules =
          [
            ./configuration.nix

            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.backupFileExtension = "hm-backup";
              home-manager.extraSpecialArgs = { inherit username theme themeName; };
              home-manager.users.${username} = {
                imports = [
                  inputs.niri.homeModules.config
                  inputs.noctalia.homeModules.default
                  inputs.zen-browser.homeModules.default
                  ./home.nix
                ];
              };
            }
          ]
          ++ nixpkgs.lib.optional (!builtins.pathExists ./hardware-configuration.nix) {
            # Fresh checkout / CI: no generated hardware-configuration.nix.
            # Real machines always have it (installer / nixos-generate-config),
            # so this minimal root is only used for evaluation without it.
            fileSystems."/" = {
              device = "/dev/null";
              fsType = "ext4";
            };
          };
      };
    };
}
