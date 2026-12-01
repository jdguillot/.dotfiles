{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.terminal.alacritty;

  settings = {
    general.working_directory = "${config.home.homeDirectory}";
    window = {
      opacity = 0.9;
      startup_mode = "Fullscreen";
    };
    font.normal.family = "FiraCode Nerd Font Mono";
    selection.save_to_clipboard = true;
    env.term = "xterm-256color";
    terminal.shell = {
      program = "${pkgs.zsh}/bin/zsh";
      # Attach-or-create, so every window joins one session.
      args = [
        "-l"
        "-c"
        "tmux new-session -A -s new-session"
      ];
    };
  };
in
{
  options.cyberfighter.features.terminal.alacritty = {
    enable = lib.mkEnableOption "Alacritty terminal emulator";

  };

  config = lib.mkIf cfg.enable {
    programs.alacritty = {
      enable = true;
      theme = lib.mkDefault "catppuccin_frappe";
      inherit settings;
    };
  };
}
