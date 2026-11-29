{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.shell;
  inherit (config.cyberfighter) profile;

  # Wrapper behind the rebuild/update aliases: one banner per stage, so the
  # two-stage runs (system, then home) are easy to find in scrollback.
  cfNix = pkgs.writeShellApplication {
    name = "cf-nix";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.ncurses
    ];
    text = builtins.readFile ./cf-nix.sh;
  };
in
{
  imports = [
    ./zsh/default.nix
    ./starship/default.nix
  ];

  options.cyberfighter.features.shell = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Shell configuration";
    };

    fish = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable Fish shell";
      };

      plugins = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
        description = "Fish plugins to install";
      };
    };

    bash = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable Bash shell";
      };
    };

    trash = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Alias `rm` to trash-put, so removals are recoverable with
          `trash-restore`.

          Turn off on hosts whose data lives outside $HOME: trash-cli only
          does same-volume renames, so `rm` fails on any other filesystem
          unless that volume gets its own top-level trash dir.
        '';
      };
    };

    extraSessionVariables = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      description = "Extra session variables";
    };

    extraAliases = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      description = "Extra shell aliases";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.enable && cfg.fish.enable) {
      programs.fish = {
        enable = true;
        interactiveShellInit = ''
          set fish_greeting # Disable greeting
        '';
        shellInit = ''
          zoxide init fish | source
          fzf --fish | source
        '';
        inherit (cfg.fish) plugins;
      };
    })

    (lib.mkIf (cfg.enable && cfg.bash.enable) {
      programs.bash = {
        enable = true;
      };
    })

    (lib.mkIf cfg.enable {
      home = {
        packages = [ cfNix ];

        sessionVariables = {
          ## Editor
          EDITOR = "nvim";

          ## Python
          PIP_REQUIRE_VIRTUALENV = "true";

          ## fzf
          FZF_DEFAULT_COMMAND = "fd --type f --strip-cwd-prefix";
        }
        // cfg.extraSessionVariables;

        shellAliases = {
          ## Overriding default operations
          ls = "eza --icons -F -H -g -h -o --group-directories-first --git -1  --tree --level=1 --ignore-glob='node_modules*'";
          ll = "ls -la";

          ## Command Presets
          pysrc = ". .venv/bin/activate";
          pynew = "python -m venv .venv && pysrc && pip install -r requirements";

          # cf-nix banners each stage; $CF_DOTFILES overrides the flake path.
          ns = "cf-nix switch";
          hs = "cf-nix home";
          nu = "cf-nix update";
          # `np` updates all pins, `np <name|group>` just those.
          np = "cf-nix pins";
          nb = "cf-nix boot";

          myip = "curl http://ip-api.com/json/ -s | jq";

          dadjoke = "dadjoke"; # Function defined in shell-functions.sh

          bwu = "export BW_SESSION=$(bw unlock --raw)";
        }
        // lib.optionalAttrs cfg.trash.enable { rm = "trash-put"; }
        // cfg.extraAliases;
      };
    })
  ];
}
