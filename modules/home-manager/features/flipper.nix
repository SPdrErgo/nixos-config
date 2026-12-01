{ lib, pkgs, ... }:
let
  runtime = with pkgs; [
    bash
    coreutils
    curl
    esptool
    findutils
    git
    gnutar
    gzip
    gnugrep
    gnused
    qFlipper
    util-linux
    xz
  ];

  wrap =
    name: script:
    pkgs.writeShellScriptBin name ''
      export PATH="${lib.makeBinPath runtime}:$PATH"
      exec ${pkgs.bash}/bin/bash ${script} "$@"
    '';
in
{
  home.packages = [
    (wrap "flipper-info" ../../../scripts/flipper-info.sh)
    (wrap "flipper-setup" ../../../scripts/flipper-setup.sh)
    (wrap "flipper-aio-flash" ../../../scripts/flipper-aio-flash.sh)
  ];
}
