{
  config,
  lib,
  ...
}:

let
  cfg = config.cyberfighter.features.terminal.ghostty;

  defaultSettings = {
    theme = "catppuccin-frappe.conf";
    fullscreen = "true";
    # Attach-or-create, so every window joins one session.
    command = "tmux new-session -A -s new-session";
    confirm-close-surface = "false";
    background-opacity = 0.9;
  };
in
{
  options.cyberfighter.features.terminal.ghostty = {
    enable = lib.mkEnableOption "Ghostty terminal emulator";

    settings = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      example = {
        fullscreen = "false";
      };
      description = "Ghostty settings merged over the module defaults; the full upstream surface, no renames.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.file = {
      ".config/ghostty/themes/catppuccin-frappe.conf".source = ./catppuccin-frappe.conf;
    };

    programs.ghostty = {
      enable = true;
      enableZshIntegration = lib.mkDefault true;
      settings = lib.recursiveUpdate defaultSettings cfg.settings;
    };
  };
}
