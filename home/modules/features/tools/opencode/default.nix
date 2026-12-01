{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.tools.opencode;

  # sopsFile override (home sops only reads secrets_common.yaml); enable only
  # where the USER age key is a recipient -- an undecryptable file kills the
  # whole user unit. Same pattern as mcp's github-pat.
  secretsYaml = ../../../../../secrets/secrets.yaml;
  remoteReady =
    cfg.remoteProvider.enable
    && builtins.pathExists secretsYaml
    && config.cyberfighter.features.sops.enable;

  # Server URLs live in sops too: they name private infrastructure the
  # public repo should not (tailnet addresses, the work domain).
  remoteSecrets = [
    "ollama-CF-access-id"
    "ollama-CF-access-key"
    "litellm-jonathan"
    "opencode-ollama-base-url"
    "opencode-ryzn-base-url"
  ];

  # opencode has no model auto-discovery, so the Ollama models map is
  # materialised into a second config file that $OPENCODE_CONFIG points at.
  syncOllamaModels = pkgs.writeShellApplication {
    name = "opencode-sync-ollama-models";
    runtimeInputs = with pkgs; [
      curl
      jq
    ];
    runtimeEnv = {
      # Seconds per Ollama API request.
      TIMEOUT = "10";
      # Cap for each synced model's `limit.context`; must match the serving
      # window of the Ollama server in opencode.json (ai.ollama.contextLength
      # on ryzn-server). /api/show reports the architectural maximum instead,
      # and with that opencode never auto-compacts: sessions just stop.
      SERVER_CONTEXT = "262144";
    };
    text = builtins.readFile ./sync-ollama-models.sh;
  };

  generatedConfig = "${config.xdg.configHome}/opencode/ollama.json";
in
{
  options.cyberfighter.features.tools.opencode = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.cyberfighter.traits.dev;
      defaultText = lib.literalExpression "config.cyberfighter.traits.dev";
      description = "Enable OpenCode, a code editor for developers. Defaults to the host's dev trait.";
    };

    remoteProvider = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Feed the `ryzn-remote` provider's credentials from sops as
          {file:...} references instead of the {env:...} placeholders in
          opencode.json. Expects ollama-CF-access-id, ollama-CF-access-key
          and litellm-jonathan in secrets/secrets.yaml; only usable where
          the user age key is a recipient of that file.
        '';
      };
    };

  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        catppuccin.opencode.enable = false;

        programs.opencode = {
          enable = true;
          # Also installed system-wide (same store path). Set here because the
          # module keys tui.json vs OpenCode 2's cli.json off this version, and
          # assumes 2.x when it is null.
          package = pkgs.opencode;
          themes = ./themes;

          # Authored as a real JSON file so editors can use the opencode schema.
          # MCP servers are merged in on top by enableMcpIntegration.
          settings = lib.importJSON ./opencode.json;

          # The custom theme: the system theme does not render under tmux.
          tui.theme = "catppuccin-frappe-term";
        };

        # opencode cannot discover models from an openai-compatible provider,
        # so the list is refreshed on activation and by running
        # `opencode-sync-ollama-models` after an `ollama pull`.
        home = {
          packages = [ syncOllamaModels ];

          # Loaded after opencode.json, so the synced provider block wins.
          sessionVariables.OPENCODE_CONFIG = generatedConfig;

          activation.opencodeOllamaModels = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            if [ -v DRY_RUN ]; then
              verboseEcho "Would sync Ollama models into ${generatedConfig}"
            else
              run ${lib.getExe syncOllamaModels} || true
            fi
          '';
        };
      }

      # Overrides the {env:...} placeholders in opencode.json (mkForce: both
      # define strings at the same path). {file:...} resolves at runtime, so
      # nothing private lands in the store or the public repo.
      (lib.mkIf remoteReady {
        programs.opencode.settings.provider = {
          ollama.options.baseURL = lib.mkForce "{file:${
            config.sops.secrets."opencode-ollama-base-url".path
          }}";
          ryzn-remote.options = {
            baseURL = lib.mkForce "{file:${config.sops.secrets."opencode-ryzn-base-url".path}}";
            apiKey = lib.mkForce "{file:${config.sops.secrets."litellm-jonathan".path}}";
            headers = {
              "CF-Access-Client-Id" = lib.mkForce "{file:${config.sops.secrets."ollama-CF-access-id".path}}";
              "CF-Access-Client-Secret" = lib.mkForce "{file:${config.sops.secrets."ollama-CF-access-key".path}}";
            };
          };
        };

        sops.secrets = lib.genAttrs remoteSecrets (_: {
          sopsFile = secretsYaml;
        });
      })
    ]
  );
}
