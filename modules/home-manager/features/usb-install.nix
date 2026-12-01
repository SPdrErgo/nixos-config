{
  config,
  lib,
  pkgs,
  ...
}:
let
  usb-install = pkgs.writeShellScriptBin "usb-install" ''
    export PATH="${
      lib.makeBinPath [
        pkgs.nix
        pkgs.coreutils
        pkgs.findutils
        pkgs.gnugrep
        pkgs.gnused
        pkgs.gnutar
        pkgs.xz
        pkgs.gzip
        pkgs.bzip2
        pkgs.zstd
        pkgs.bash
      ]
    }:$PATH"
    export USB_INSTALL_SELF=${../../../scripts/usb-install.sh}
    exec ${pkgs.bash}/bin/bash "$USB_INSTALL_SELF" "$@"
  '';
in
{
  home.packages = [ usb-install ];

  home.sessionPath = [
    "${config.home.homeDirectory}/.local/bin"
    "${config.home.homeDirectory}/.local/state/nix/profiles/office/bin"
  ];
}
