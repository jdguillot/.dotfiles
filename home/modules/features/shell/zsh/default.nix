{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.shell.zsh;
in
{
  options.cyberfighter.features.shell.zsh = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Zsh shell";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.zsh = {
      enable = true;
      # Off: compinit is run lazily below instead.
      enableCompletion = false;
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;

      history.size = 10000;

      initContent = ''
        # Skip compinit security checks (speeds up startup significantly)
        # compinit is handled by oh-my-zsh, but we can optimize it
        # Skip insecure directory checks for compinit
        ZSH_DISABLE_COMPFIX=true


        # Lazy load completions - only initialize when first tab completion is used
        # This dramatically speeds up shell startup
        autoload -Uz compinit

        # Only regenerate compdump once a day
        if [[ -n ~/.zcompdump(#qN.mh+24) ]]; then
          compinit -i -C
        else
          compinit -i
        fi


        # Source shell functions first (needed for startup joke)
        source ${../shell-functions.sh}

        eval "$(starship init zsh)"
        eval "$(zoxide init zsh)"
        fastfetch


        if command -v nix-your-shell > /dev/null; then
          nix-your-shell zsh | source /dev/stdin
        fi



      '';

      oh-my-zsh = {
        enable = true;
        plugins = [
          "git"
          "fzf"
          "gh"
        ];
      };
    };
  };
}
