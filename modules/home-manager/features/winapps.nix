{ lib, ... }:
let
  example = ''
    # WinApps configuration. Fill in your Windows account and VM settings.
    # Keep this file private: chmod 600 ~/.config/winapps/winapps.conf

    RDP_USER="WindowsUser"
    RDP_PASS="WindowsPassword"
    RDP_DOMAIN=""
    # libvirt: leave empty to auto-detect the VM address.
    # docker/podman: 127.0.0.1
    RDP_IP=""
    RDP_PORT="3389"
    VM_NAME="RDPWindows"
    WAFLAVOR="libvirt"

    RDP_SCALE="100"
    RDP_DESKTOP_SCALE="inherit"
    REMOVABLE_MEDIA="/run/media"
    RDP_FLAGS="/cert:tofu /sound /microphone +home-drive"
    RDP_FLAGS_NON_WINDOWS=""
    RDP_FLAGS_WINDOWS=""

    DEBUG="true"
    AUTOPAUSE="off"
    AUTOPAUSE_TIME="300"
  '';
in
{
  home.file.".config/winapps/winapps.conf.example".text = example;

  home.activation.winappsConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        conf="$HOME/.config/winapps/winapps.conf"
        if [ ! -f "$conf" ]; then
          mkdir -p "$HOME/.config/winapps"
          cat > "$conf" <<'WINAPPS_CONF_EOF'
    ${example}
    WINAPPS_CONF_EOF
          chmod 600 "$conf"
        fi
  '';
}
