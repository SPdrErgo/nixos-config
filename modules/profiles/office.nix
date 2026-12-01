{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.profiles.office;
in
{
  options.profiles.office.enable = lib.mkEnableOption "office suite (LibreOffice, OnlyOffice, spellcheck, document fonts)";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      libreoffice-fresh
      onlyoffice-desktopeditors
      hunspellDicts.ru_RU
      hunspellDicts.en_US
      hyphenDicts.ru_RU
      hyphenDicts.en_US
    ];

    fonts.packages = with pkgs; [
      liberation_ttf
      dejavu_fonts
      noto-fonts
      noto-fonts-cjk-sans
      corefonts # Times New Roman, Arial, Courier New, ...
    ];
  };
}
