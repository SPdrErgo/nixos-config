{
  lib,
  stdenv,
  fetchurl,
  buildFHSEnv,
  bash,
  zstd,
}:
let
  version = "4.8.3";

  happTree = stdenv.mkDerivation {
    pname = "happ-unwrapped";
    inherit version;

    src = fetchurl {
      url = "https://github.com/Happ-proxy/happ-desktop/releases/download/${version}/Happ.linux.x64.deb";
      hash = "sha256-fGpPZcgdH+u7AKwDbnn7nVGhdFk39tptTV2F6eYt6e0=";
    };

    nativeBuildInputs = [ zstd ];

    unpackPhase = ''
      ar x $src
      mkdir -p data control
      tar --zstd -xf data.tar.zst -C data
      tar --zstd -xf control.tar.zst -C control
    '';

    installPhase = ''
      mkdir -p $out
      cp -a data/. $out/
      mkdir -p $out/share/applications $out/share/icons $out/bin
      cp -a data/usr/share/applications/. $out/share/applications/ 2>/dev/null || true
      cp -a data/usr/share/icons/. $out/share/icons/ 2>/dev/null || true
      substituteInPlace $out/share/applications/Happ.desktop \
        --replace-fail '/opt/happ/bin/Happ' 'happ' 2>/dev/null || true

      cat > $out/bin/happ-run <<EOF
      #!${bash}/bin/bash
      export LD_LIBRARY_PATH="$out/opt/happ/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      export QT_PLUGIN_PATH="$out/opt/happ/lib/plugins"
      export QML2_IMPORT_PATH="$out/opt/happ/lib/qml"
      export QT_QPA_PLATFORM_PLUGIN_PATH="$out/opt/happ/lib/plugins/platforms"
      exec "$out/opt/happ/bin/Happ" "\$@"
      EOF
      chmod +x $out/bin/happ-run

      cat > $out/bin/happd-run <<EOF
      #!${bash}/bin/bash
      export LD_LIBRARY_PATH="$out/opt/happ/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      exec "$out/opt/happ/bin/happd" "\$@"
      EOF
      chmod +x $out/bin/happd-run
    '';

    meta = with lib; {
      description = "Official Happ VPN client (unwrapped, closed source)";
      homepage = "https://github.com/Happ-proxy/happ-desktop";
      platforms = [ "x86_64-linux" ];
    };
  };

  targetPkgs =
    pkgs: with pkgs; [
      stdenv.cc.cc.lib
      zlib
      openssl
      cacert
      libGL
      libglvnd
      libx11
      libxcb
      libxkbcommon
      fontconfig
      freetype
      dbus
      glib
      alsa-lib
      libpulseaudio
      cups
      expat
      nss
      nspr
      libdrm
      mesa
      libxcomposite
      libxdamage
      libxrandr
      libxfixes
      libxrender
      libxi
      libxtst
      libsm
      libice
      libxscrnsaver
      libgbm
      libxshmfence
      pango
      cairo
      at-spi2-atk
      at-spi2-core
      wayland
      libgpg-error
      libgcrypt
      krb5
      e2fsprogs
      util-linux
      systemd
      libnotify
      libsecret
      bash
      coreutils
    ];

  happ = buildFHSEnv {
    name = "happ";
    targetPkgs = targetPkgs;
    runScript = "${happTree}/bin/happ-run";
    meta = {
      description = "Happ VPN client";
      mainProgram = "happ";
      platforms = [ "x86_64-linux" ];
    };
  };

  happd = buildFHSEnv {
    name = "happd";
    targetPkgs = targetPkgs;
    runScript = "${happTree}/bin/happd-run";
  };
in
{
  inherit happ happd happTree;
}
