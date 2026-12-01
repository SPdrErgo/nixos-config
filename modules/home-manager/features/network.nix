{ pkgs, ... }:
let
  happ = pkgs.callPackage ../../../pkgs/happ.nix { };
  zapret-control = pkgs.callPackage ../../../pkgs/zapret-gui.nix { };
in
{
  home.packages = [
    happ.happ
    zapret-control
  ];

  xdg.desktopEntries.zapret-control = {
    name = "Zapret Control";
    genericName = "DPI bypass control";
    comment = "Control the native NixOS zapret service";
    exec = "${zapret-control}/bin/zapret-control";
    icon = "preferences-system-network";
    terminal = false;
    categories = [
      "Network"
      "Settings"
    ];
  };

  xdg.desktopEntries.happ = {
    name = "Happ";
    genericName = "VPN client";
    comment = "Official Happ proxy/VPN client";
    exec = "${happ.happ}/bin/happ %f";
    icon = "network-vpn";
    terminal = false;
    categories = [
      "Network"
      "Utility"
    ];
    mimeType = [
      "application/x-happ"
      "application/json"
    ];
  };
}
