{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.profiles.happ;
  happ = pkgs.callPackage ../../pkgs/happ.nix { };
in
{
  options.profiles.happ.enable = lib.mkEnableOption "Happ VPN daemon and official client support";

  config = lib.mkIf cfg.enable {
    systemd.services.happd = {
      description = "Happ Process Control Daemon";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${happ.happd}/bin/happd";
        Restart = "always";
        RestartSec = "5s";
        KillMode = "mixed";
        KillSignal = "SIGTERM";
        TimeoutStopSec = "10s";
      };
    };

    system.activationScripts.happOpt = lib.stringAfter [ "users" ] ''
      mkdir -p /opt
      ln -sfn ${happ.happTree}/opt/happ /opt/happ
    '';
  };
}
