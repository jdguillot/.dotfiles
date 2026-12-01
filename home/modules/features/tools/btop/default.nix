{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.tools.btop;
in
{
  options.cyberfighter.features.tools.btop = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "btop system monitor";
    };
  };

  config = lib.mkIf cfg.enable {
    home.file = {
      ".config/btop/themes/nord-cold.theme".source = ./nord-cold.theme;
      # ".config/btop/themes/catppuccin_frappe.theme".source = ./catppuccin_frappe.theme;
    };

    programs.btop = {
      enable = true;
      settings = {
        # color_theme = cfg.theme;
      };
    };
  };
}
