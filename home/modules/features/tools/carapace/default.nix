{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.tools.carapace;
in
{
  options.cyberfighter.features.tools.carapace = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Carapace multi-shell completion";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.carapace = {
      enable = true;
      enableZshIntegration = true;
      enableBashIntegration = false;
      enableFishIntegration = false;
    };
  };
}
