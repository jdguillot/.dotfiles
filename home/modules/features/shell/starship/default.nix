{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.shell.starship;
in
{
  options.cyberfighter.features.shell.starship = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Starship cross-shell prompt";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.starship = {
      enable = true;
      settings = with builtins; fromTOML (readFile ./starship.toml);
    };
  };
}
