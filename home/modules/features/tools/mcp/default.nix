{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.tools.mcp;
  dotfilesPath = "${config.home.homeDirectory}/.dotfiles";
  projectsPath = "${config.home.homeDirectory}/projects";
  # Needs an explicit sopsFile override (home-manager sops only reads
  # secrets_common.yaml). enableGitHub must stay off where the user key
  # cannot decrypt it -- one undecryptable file kills the whole user unit.
  secretsYaml = ../../../../../secrets/secrets.yaml;
  secretsYamlExists = builtins.pathExists secretsYaml;
  # Only wire the token when sops is on for this home: declaring a secret
  # without a key source trips sops-nix's assertion.
  githubReady = wanted "github" && secretsYamlExists && config.cyberfighter.features.sops.enable;
  bb = config.cyberfighter.features.tools.backblaze;
  backblazeReady = wanted "backblaze" && bb.enable && bb.credentials.enable;
  tn = cfg.truenas;
  truenasReady = wanted "truenas" && config.cyberfighter.features.sops.enable;
  truenasPackage = import ./truenas-mcp.nix { inherit pkgs; };
  # Registered under mcp/ so the files can't collide with a flat secret
  # of the same name (the ssh module's "truenas" host entry).
  tnName = key: "mcp/${key}";
  tnSecret = key: config.sops.secrets.${tnName key}.path;
  # The server reads its systems from a JSON file; host and owner are
  # private, so it is written from sops at launch, somewhere the server may
  # rewrite it (it records each key's id there).
  truenasLauncher = pkgs.writeShellApplication {
    name = "truenas-mcp";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      dir="''${XDG_RUNTIME_DIR:-$(mktemp -d)}/truenas-mcp"
      mkdir -p "$dir"
      chmod 700 "$dir"
      umask 077
      host=$(sed -E 's#^[a-z]+://##; s#/.*$##' "${tnSecret tn.urlSecret}")
      user=$(cat "${tnSecret tn.userSecret}")
      tmp=$(mktemp -p "$dir")
      jq -n --arg host "$host" --arg user "$user" '{
        readOnly: true,
        systems: [{ name: "truenas", host: $host, username: $user, apiKeyEnv: "TRUENAS_API_KEY" }]
      }' > "$tmp"
      mv "$tmp" "$dir/config.json"
      TRUENAS_API_KEY=$(cat "${tnSecret tn.keySecret}")
      export TRUENAS_API_KEY
      ${lib.optionalString (tn.tlsCaSecret != null) ''
        export NODE_EXTRA_CA_CERTS="${tnSecret tn.tlsCaSecret}"
      ''}
      exec ${truenasPackage}/bin/truenas-mcp --config "$dir/config.json" "$@"
    '';
  };

  # One catalog drives everything; per-entry `default` decides whether a
  # server ships globally, and cfg.use.<name> overrides it per home.
  # Servers defaulting off cost context in every session for clients that
  # load schemas upfront (opencode, Copilot) -- scope those to the repos
  # that need them via project config instead (.mcp.json for Claude Code,
  # opencode.json for opencode); the mcp-nixos binary ships in devPackages
  # so bare commands resolve.
  catalog = {
    filesystem = {
      default = true;
      server = {
        command = "${pkgs.mcp-server-filesystem}/bin/mcp-server-filesystem";
        args = [
          dotfilesPath
          projectsPath
        ];
      };
    };

    # Prefer per-project config in nix-heavy repos.
    nixos = {
      default = false;
      server.command = "${pkgs.mcp-nixos}/bin/mcp-nixos";
    };

    # The gh CLI covers the same ground from Bash at zero standing context
    # cost; only usable on hosts whose user age key is a recipient of
    # secrets/secrets.yaml.
    github = {
      default = false;
      server = {
        command = "${pkgs.github-mcp-server}/bin/github-mcp-server";
        # The default subcommand prints help and exits; `stdio` starts the MCP server.
        args = [ "stdio" ];
        env = {
          # File reference: the token is decrypted into a 0400 secret path by
          # sops-nix and handed to the process, never written into the config.
          GITHUB_PERSONAL_ACCESS_TOKEN = {
            file = config.sops.secrets.${cfg.githubTokenSecret}.path;
          };
        };
      };
    };

    context7 = {
      default = true;
      server = {
        command = "${pkgs.context7-mcp}/bin/context7-mcp";
        env = lib.optionalAttrs (cfg.context7ApiKey != null) {
          CONTEXT7_API_KEY = cfg.context7ApiKey;
        };
      };
    };

    # Backblaze's official server. Tools register per the key's capabilities,
    # so a read-only key gets the read-only set. Secret sink off: on, it logs
    # keys it creates to a plaintext ~/.b2-mcp/secrets.jsonl.
    backblaze = {
      default = false;
      server = {
        command = "${bb.mcpPackage}/bin/b2-mcp";
        args = [ "stdio" ];
        env = {
          B2_APPLICATION_KEY_ID.file = config.sops.secrets.${bb.credentials.keyIdSecret}.path;
          B2_APPLICATION_KEY.file = config.sops.secrets.${bb.credentials.keySecret}.path;
          B2_SECRET_SINK = "off";
        }
        // lib.optionalAttrs (bb.region != null) { B2_REGION = bb.region; };
      };
    };

    # TrueNAS's official server, read-only: write tools are hidden, and a key
    # owned by a Read-Only Administrator makes TrueNAS refuse writes too.
    truenas = {
      default = false;
      server.command = lib.getExe truenasLauncher;
    };

    # curl covers most retrieval from Bash.
    fetch = {
      default = false;
      server.command = "${pkgs.mcp-server-fetch}/bin/mcp-server-fetch";
    };

    # Superseded by the agent-browser CLI (tools.agentBrowser). Wrapped by
    # nixpkgs with its own chromium (PLAYWRIGHT_BROWSERS_PATH), so it works
    # without a system browser install.
    playwright = {
      default = false;
      server.command = "${pkgs.playwright-mcp}/bin/playwright-mcp";
    };
  };

  wanted = name: cfg.use.${name} or catalog.${name}.default;

  # programs.mcp servers with file-ref env values moved into a launcher that
  # reads the files, for clients that only take literal env (Claude, tmuxai).
  wrappedMcpJson = (pkgs.formats.json { }).generate "wrapped-mcp.json" {
    mcpServers = lib.mapAttrs (
      name: server:
      lib.hm.mcp.transformMcpServer {
        inherit server;
        exclude = [ "enabled" ];
        extraTransforms = [ (lib.hm.mcp.wrapEnvFilesCommand { inherit pkgs name; }) ];
      }
    ) config.programs.mcp.servers;
  };
  # github, backblaze and truenas additionally need their credentials wired.
  active =
    name:
    if name == "github" then
      githubReady
    else if name == "backblaze" then
      backblazeReady
    else if name == "truenas" then
      truenasReady
    else
      wanted name;
in
{
  options.cyberfighter.features.tools.mcp = {
    enable = lib.mkEnableOption "shared MCP servers for AI coding assistants" // {
      default = config.cyberfighter.traits.dev;
      defaultText = lib.literalExpression "config.cyberfighter.traits.dev";
    };

    use = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      example = lib.literalExpression "{ github = true; playwright = true; }";
      description = "Per-server overrides of the catalog defaults (${lib.concatStringsSep ", " (lib.attrNames catalog)}).";
    };

    githubTokenSecret = lib.mkOption {
      type = lib.types.str;
      default = "github-pat";
      description = "Name of the sops secret holding the GitHub token, expected in secrets/secrets.yaml. Only usable on hosts whose user age key is a recipient of that file.";
    };

    truenas = {
      urlSecret = lib.mkOption {
        type = lib.types.str;
        default = "truenas/url";
        description = "sops secret (secrets/secrets.yaml) with the TrueNAS host[:port]; a URL is reduced to its host.";
      };
      userSecret = lib.mkOption {
        type = lib.types.str;
        default = "truenas/api-user";
        description = "sops secret with the user that owns the API key.";
      };
      keySecret = lib.mkOption {
        type = lib.types.str;
        default = "truenas/api-key";
        description = "sops secret with the API key (give its user the Read-Only Administrator role).";
      };
      tlsCaSecret = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "truenas/tls-ca";
        description = "Optional sops secret with a PEM certificate to trust (TrueNAS's self-signed one), passed to Node as NODE_EXTRA_CA_CERTS.";
      };
    };

    context7ApiKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "ctx7-...";
      description = "Optional Context7 API key; without it the anonymous free tier is used.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.use == { } || lib.all (n: catalog ? ${n}) (lib.attrNames cfg.use);
        message = "cyberfighter.features.tools.mcp.use names unknown servers: ${
          lib.concatStringsSep ", " (lib.filter (n: !(catalog ? ${n})) (lib.attrNames cfg.use))
        }. Known: ${lib.concatStringsSep ", " (lib.attrNames catalog)}.";
      }
      {
        assertion = !(wanted "backblaze") || (bb.enable && bb.credentials.enable);
        message = "cyberfighter.features.tools.mcp.use.backblaze needs cyberfighter.features.tools.backblaze.credentials.enable (the key comes from sops).";
      }
      {
        assertion = !(wanted "truenas") || config.cyberfighter.features.sops.enable;
        message = "cyberfighter.features.tools.mcp.use.truenas needs cyberfighter.features.sops.enable (the URL and key come from sops).";
      }
    ];

    # sopsFile override; only works where the user age key is a recipient
    # of secrets/secrets.yaml -- gate use.github and use.truenas per host.
    sops.secrets = lib.mkMerge [
      {
        ${cfg.githubTokenSecret} = lib.mkIf githubReady {
          sopsFile = secretsYaml;
        };
      }
      (lib.mkIf truenasReady (
        lib.listToAttrs (
          map
            (key: {
              name = tnName key;
              value = {
                inherit key;
                sopsFile = secretsYaml;
              };
            })
            (
              [
                tn.urlSecret
                tn.userSecret
                tn.keySecret
              ]
              ++ lib.optional (tn.tlsCaSecret != null) tn.tlsCaSecret
            )
        )
      ))
    ];
    # Single source of truth for MCP servers; consumers below pick these up.
    programs.mcp = {
      enable = true;
      servers = lib.mapAttrs (_: entry: entry.server) (lib.filterAttrs (name: _: active name) catalog);
    };

    # Copilot CLI: generates ~/.copilot/mcp-config.json from programs.mcp.
    # The binary itself is installed system-wide (cyberfighter.packages).
    programs.github-copilot-cli = {
      enable = true;
      package = null;
      enableMcpIntegration = true;
    };

    # OpenCode: servers are merged into ~/.config/opencode/opencode.json.
    programs.opencode.enableMcpIntegration = true;

    # Crush: servers are merged into ~/.config/crush/crush.json; env file
    # refs become $(cat ...) substitutions crush expands at startup.
    programs.crush.enableMcpIntegration = true;

    # TmuxAI has no home-manager module; render its mcp.json (same
    # mcpServers shape as Claude's) from programs.mcp. File-ref env values
    # get a launcher-script wrapper -- tmuxai only expands env vars.
    xdg.configFile."tmuxai/mcp.json" = lib.mkIf config.cyberfighter.features.tools.tmuxai.enable {
      source = wrappedMcpJson;
    };

    # Claude Code only reads user-scope servers from mutable ~/.claude.json;
    # merge at activation (declared servers win, manual ones preserved). The
    # wrapped form: Claude passes `{file:...}` env values through literally.
    home.activation.claudeMcpServers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      claudeJson="${config.home.homeDirectory}/.claude.json"
      mcpJson="${wrappedMcpJson}"
      if [ -f "$mcpJson" ]; then
        if [ -v DRY_RUN ]; then
          verboseEcho "Would merge MCP servers from $mcpJson into $claudeJson"
        elif [ ! -f "$claudeJson" ]; then
          ${pkgs.jq}/bin/jq '{ mcpServers: .mcpServers }' "$mcpJson" > "$claudeJson"
        else
          tmp=$(mktemp)
          ${pkgs.jq}/bin/jq --slurpfile mcp "$mcpJson" \
            '.mcpServers = ((.mcpServers // {}) + $mcp[0].mcpServers)' \
            "$claudeJson" > "$tmp" && mv "$tmp" "$claudeJson"
        fi
      fi
    '';
  };
}
