{
  lib,
  rustPlatform,
  pkg-config,
  gtk4,
  wrapGAppsHook4,
}:
rustPlatform.buildRustPackage {
  pname = "zapret-control";
  version = "0.1.0";

  src = ./zapret-gui;

  cargoHash = "sha256-uGXF8knkFxfmT/zQUZDhkNAZ6Q7+YeF1jIp4kTxbMcg=";

  nativeBuildInputs = [
    pkg-config
    wrapGAppsHook4
  ];

  buildInputs = [ gtk4 ];

  doCheck = false;

  meta = with lib; {
    description = "Rust/GTK4 control panel for the NixOS zapret service";
    license = licenses.mit;
    mainProgram = "zapret-control";
    platforms = platforms.linux;
  };
}
