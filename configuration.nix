# Portable NixOS 26.05 reference configuration.
# Machine-specific hardware-configuration.nix is NOT in the repo: generate it
# with `nixos-generate-config` (the installer below does not copy one in).
# User-level settings live in ./home.nix (home-manager).
{
  config,
  lib,
  pkgs,
  inputs,
  username,
  theme,
  ...
}:

let
  # install-iso touches ./install-minimal.nix before the first nixos-install
  # and removes it afterwards: the initial system is built without the heavy
  # profiles and nix-security-box, and the next `rebuild` downloads the full set.
  minimal = builtins.pathExists ./install-minimal.nix;
in
{
  imports = [
    ./modules/profiles/dev.nix
    ./modules/profiles/office.nix
    ./modules/profiles/winapps.nix
    ./modules/profiles/happ.nix
    ./modules/profiles/ctf.nix
  ]
  ++ lib.optionals (!minimal) [
    ./modules/nix-security-box/windows.nix
    ./modules/nix-security-box/generic.nix
    ./modules/nix-security-box/ldap.nix
  ]
  ++ lib.optional (builtins.pathExists ./hardware-configuration.nix) ./hardware-configuration.nix;

  # --- Profiles -----------------------------------------------------------
  # Toggle optional package sets here. Disable a profile to rebuild without
  # those packages at all (they leave the system closure on the next switch).
  # During the first install (minimal marker present) everything is off.
  profiles = {
    dev.enable = !minimal;
    office.enable = !minimal;
    winapps.enable = !minimal;
    happ.enable = !minimal;
    ctf.enable = !minimal;
    ctf.heavy.enable = !minimal;
  };

  # --- Boot ---------------------------------------------------------------
  # GRUB (UEFI) + os-prober: the boot menu also lists Windows in dual-boot.
  boot.loader.grub = {
    enable = true;
    device = "nodev";
    efiSupport = true;
    useOSProber = true;
    # Shared ESP with Windows: keep only a few generations so it does not fill.
    configurationLimit = 5;
  };
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # --- Networking ---------------------------------------------------------
  networking.hostName = "nixos";
  networking.networkmanager.enable = true;

  # Firewall stays enabled. Open ports here if a service needs them, e.g.:
  # networking.firewall.allowedTCPPorts = [ 8080 ];

  # --- Locale / time ------------------------------------------------------
  time.timeZone = "Europe/Moscow";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "ru_RU.UTF-8";
    LC_IDENTIFICATION = "ru_RU.UTF-8";
    LC_MEASUREMENT = "ru_RU.UTF-8";
    LC_MONETARY = "ru_RU.UTF-8";
    LC_NAME = "ru_RU.UTF-8";
    LC_NUMERIC = "ru_RU.UTF-8";
    LC_PAPER = "ru_RU.UTF-8";
    LC_TELEPHONE = "ru_RU.UTF-8";
    LC_TIME = "ru_RU.UTF-8";
  };

  # --- Desktop (niri / Wayland) -------------------------------------------
  services.xserver.enable = true;
  services.displayManager.ly.enable = true;

  # Login screen: colours come from themes.nix (see the `theme` argument).
  # Animation is "gameoflife" for most themes and "matrix" for the ascii one.
  # Colors are 0xSSRRGGBB (see `res/config.ini` in the ly sources).
  services.displayManager.ly.settings = {
    animation = theme.lyAnimation;
    bg = "0x00${theme.bg}";
    fg = "0x00${theme.fg}";
    border_fg = "0x00${theme.accent}";
    gameoflife_fg = "0x00${theme.accent}";
    cmatrix_fg = "0x00${theme.accent}";
    cmatrix_head_col = "0x01${theme.brightWhite}";
    gameoflife_frame_delay = 6;
    gameoflife_initial_density = "0.4";
    gameoflife_entropy_interval = 10;
  };

  services.xserver.xkb = {
    layout = "us,ru";
    variant = "";
    options = "grp:win_space_toggle";
  };

  services.libinput.enable = true;
  services.printing.enable = true;

  # Removable media: gvfs for Thunar/Nautilus, udisks2 as the backend.
  services.gvfs.enable = true;
  services.udisks2.enable = true;

  # Flipper Zero USB access without root (QFlipper ships udev rules).
  services.udev.packages = [ pkgs.qFlipper ];

  # ESP32-S2 (AIO board) and CP210x serial ports: grant the active user access.
  services.udev.extraRules = ''
    SUBSYSTEM=="tty", ATTRS{idVendor}=="303a", TAG+="uaccess"
    SUBSYSTEM=="tty", ATTRS{idVendor}=="10c4", TAG+="uaccess"
  '';

  # Niri (Wayland session, started by the `ly` display manager).
  programs.niri.enable = true;

  # Let active local members of `wheel` mount/unlock disks via udisks2 without
  # a polkit password prompt. Only non-system udisks2 actions: internal
  # (system) partitions still require authentication.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (subject.local && subject.active && subject.isInGroup("wheel") &&
          (action.id == "org.freedesktop.udisks2.filesystem-mount" ||
           action.id == "org.freedesktop.udisks2.encrypted-unlock")) {
        return polkit.Result.YES;
      }
    });
  '';

  # --- Graphics / gaming --------------------------------------------------
  # 32-bit graphics are required by Steam and many Wine/Proton games.
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };
  programs.steam.enable = true;

  # Native NixOS zapret service. Portable-mode GUIs are gone: this runs
  # nfqws as a hardened systemd unit and installs the NFQUEUE rules itself.
  # Tune params for your ISP with:
  #   nix-shell -p iptables zapret --command blockcheck
  services.zapret = {
    enable = true;
    whitelist = [
      "youtube.com"
      "googlevideo.com"
      "ytimg.com"
      "youtu.be"
      "discord.com"
      "discord.gg"
      "discordapp.com"
      "discordapp.net"
      "discord.media"
      "gateway.discord.gg"
      "cdn.discordapp.com"
    ];
    params = [
      "--dpi-desync=fake,disorder2"
      "--dpi-desync-ttl=1"
      "--dpi-desync-autottl=2"
    ];
    httpSupport = true;
    httpMode = "first";
    udpSupport = false;
  };

  # --- Audio --------------------------------------------------------------
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # --- Power --------------------------------------------------------------
  # Noctalia's battery widget and control-center power tab read UPower over
  # D-Bus; without this service the widget hides itself.
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;

  # --- Users --------------------------------------------------------------
  # Username comes from ./user-local.nix (installer) or ./user.nix (default).
  users.users.${username} = {
    isNormalUser = true;
    description = username;
    extraGroups = [
      "networkmanager"
      "wheel"
      "dialout"
    ];
    shell = pkgs.zsh;
  };

  # SSH is intentionally disabled in this reference config.
  # Enable it yourself (add your key first!):
  #
  # services.openssh = {
  #   enable = true;
  #   settings.PasswordAuthentication = false;
  # };
  # users.users.${username}.openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAA..." ];

  # --- Nix ----------------------------------------------------------------
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
      "ca-derivations"
    ];
    auto-optimise-store = true;
    # Only root is trusted. The desktop user rebuilds via sudo (rebuild.sh);
    # scripts/cached-build.sh re-executes itself with sudo when needed.
    trusted-users = [ "root" ];

    # Binary caches. Nix tries them in priority order and moves to the next
    # one when a mirror is down; Yandex usually works from Russia, SJTU is a
    # last-resort mirror of cache.nixos.org.
    connect-timeout = 10;
    stalled-download-timeout = 30;
    download-attempts = 3;
    substituters = [
      "https://mirror.yandex.ru/nixos/?priority=10"
      "https://cache.nixos.org/?priority=40"
      "https://niri.cachix.org/?priority=50"
      "https://noctalia.cachix.org/?priority=60"
      "https://winapps.cachix.org/?priority=70"
      "https://mirror.sjtu.edu.cn/nix-channels/store?priority=90"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "niri.cachix.org-1:Wv0OmO7PsuocRKzfDoJ3mulSl7Z6oezYhGhR+3W2964="
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "winapps.cachix.org-1:HI82jWrXZsQRar/PChgIx1unmuEsiQMQq+zt05CD36g="
    ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  nix.optimise.automatic = true;

  nixpkgs.config.allowUnfree = true;

  # --- Packages -----------------------------------------------------------
  programs.firefox.enable = true;
  programs.zsh.enable = true; # required for users.users.*.shell = pkgs.zsh

  environment.systemPackages = with pkgs; [
    # base
    git
    shadow # chpasswd: used by the installer to set root/user passwords
    neovim
    wget
    curl
    htop
    tmux
    ripgrep
    fd
    jq
    tree
    unzip
    p7zip
    file
    rsync

    # development
    python3
    gcc
    gnumake

    # network / DPI bypass (nfqws/tpws need root)
    zapret
    amneziawg-tools
    amneziawg-go

    # hardware / devices
    qFlipper

    # CTF / security tools come from profiles.ctf (modules/profiles/ctf.nix).
  ];

  # --- Misc ---------------------------------------------------------------
  system.stateVersion = "26.05";
}
