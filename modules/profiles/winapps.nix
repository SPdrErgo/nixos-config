{
  config,
  lib,
  pkgs,
  username,
  winapps,
  ...
}:
let
  cfg = config.profiles.winapps;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  options.profiles.winapps.enable = lib.mkEnableOption "WinApps (Windows apps via RDP/libvirt)";

  config = lib.mkIf cfg.enable {
    virtualisation.libvirtd.enable = true;
    programs.virt-manager.enable = true;

    environment.systemPackages = [
      winapps.packages.${system}.winapps
      winapps.packages.${system}.winapps-launcher
      pkgs.freerdp
      pkgs.iproute2
      pkgs.libnotify
      pkgs.dialog
      pkgs.netcat-openbsd
      pkgs.curl
    ];

    users.users.${username}.extraGroups = [
      "libvirtd"
      "kvm"
    ];
  };
}
