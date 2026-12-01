# Wallpapers shipped with the repo live in ../../assets/wallpapers and are
# linked to ~/.config/wallpapers, where noctalia looks for them.
#
# Extra wallpapers without touching git: drop files into the gitignored
# ../../assets/wallpapers-local. They are picked up on the next rebuild and
# appear in the noctalia wallpaper picker together with the tracked ones.
{ lib, pkgs, ... }:
let
  wallpapers = ../../assets/wallpapers;
  wallpapersLocal = ../../assets/wallpapers-local;

  mergedWallpapers = pkgs.symlinkJoin {
    name = "wallpapers";
    paths = [ wallpapers ] ++ lib.optional (builtins.pathExists wallpapersLocal) wallpapersLocal;
  };
in
{
  xdg.configFile."wallpapers".source = mergedWallpapers;
}
