{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.helixnotes;
in
{
  options.cyberfighter.features.helixnotes = {
    enable = lib.mkEnableOption "HelixNotes, a local Markdown notes app";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.helixnotes ];
  };
}
