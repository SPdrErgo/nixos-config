{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.profiles.dev;

  fullPycharm =
    if cfg.pycharmSrc != null then
      pkgs.jetbrains.pycharm.overrideAttrs (old: {
        src = pkgs.fetchurl {
          url = "file://${cfg.pycharmSrc}";
          hash = old.src.outputHash;
          name = old.src.name;
        };
      })
    else
      pkgs.jetbrains.pycharm;
in
{
  options.profiles.dev = {
    enable = lib.mkEnableOption "Python, Rust and C/C++ development toolchains";

    pycharm = lib.mkOption {
      type = lib.types.enum [
        "oss"
        "full"
        "none"
      ];
      default = "oss";
      description = ''
        PyCharm variant. "oss" is the free source build (no JetBrains
        download, works when download.jetbrains.com returns 451).
        "full" is the official PyCharm and needs pycharmSrc or a working
        download.jetbrains.com connection.
      '';
    };

    pycharmSrc = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        Local pycharm-<version>.tar.gz for pycharm = "full".
        Put it in /etc/nixos and point this option at it.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    nixpkgs.config.permittedInsecurePackages = [ "pycharm-oss-2025.3.3" ];

    # PyCharm's system-Python provider scans /usr/bin and /usr/local/bin, not
    # NixOS profiles. Expose the Nix Python there so the IDE does not try to
    # download its own interpreter and crash with "Collection is empty".
    system.activationScripts.pycharmSystemPython = lib.stringAfter [ "users" ] ''
      mkdir -p /usr/local/bin
      ln -sfn ${pkgs.python3}/bin/python3 /usr/local/bin/python
      ln -sfn ${pkgs.python3}/bin/python3 /usr/local/bin/python3
      ln -sfn ${pkgs.python3}/bin/python3 /usr/local/bin/python3.${lib.versions.majorMinor pkgs.python3.version}
    '';

    environment.systemPackages =
      with pkgs;
      [
        # Python
        python3Packages.pip
        python3Packages.virtualenv
        python3Packages.ipython
        python3Packages.pytest
        uv
        ruff
        pyright

        # Rust
        rustc
        cargo
        clippy
        rustfmt
        rust-analyzer
        cargo-watch
        cargo-edit

        # C / C++
        gcc
        clang
        clang-tools
        cmake
        ninja
        gnumake
        pkg-config
        gdb
        valgrind
        autoconf
        automake
        libtool
        bear
        ccache

        # Hardware tools
        esptool

        # Native dependencies useful for Rust/C projects
        openssl

        (writeShellScriptBin "pycharm-fetch" ''
          export PATH="${
            lib.makeBinPath [
              curl
              coreutils
              nix
              bash
            ]
          }:$PATH"
          exec ${bash}/bin/bash ${../../scripts/pycharm-fetch.sh} "$@"
        '')
      ]
      ++ lib.optionals (cfg.pycharm == "oss") [ pkgs.jetbrains.pycharm-oss ]
      ++ lib.optionals (cfg.pycharm == "full") [ fullPycharm ];
  };
}
