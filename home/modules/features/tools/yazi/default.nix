{
  config,
  lib,
  ...
}:

let
  cfg = config.cyberfighter.features.tools.yazi;
in
{
  options.cyberfighter.features.tools.yazi = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Yazi file explorer";
    };
  };

  config = lib.mkIf cfg.enable {
    home.file = {
      # ".config/yazi/theme.toml".source = ./catppuccin-frappe-blue.toml;
    };
    programs.yazi = {
      enable = true;
      settings = {
      };
      shellWrapperName = "y";
    };
  };
}
