# ComfyUI itself, as a docker compose project -- deliberately not packaged
# in the flake: custom nodes pip-install at runtime (impossible in a
# read-only Nix python env), and a bad release must never block a rebuild.
#
# Same pattern as the traefik module: native compose.yaml with @NAME@
# placeholders rendered from the options below; the module deploys it to
# /etc/comfyui, owns the bind-mount dirs, and runs a boot-time oneshot.
# Model downloads are ./default.nix; the OpenAI images shim is ./openai-api.nix.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.ai.comfyui.server;
  traefikCfg = config.cyberfighter.features.traefik;

  # Owner of the bind-mount directories, so models and outputs need no sudo.
  user = config.cyberfighter.system.username;
  group = "users";

  # Machine-recreatable state: cache/, nodes/ and models/ bind mounts.
  dataDir = "/var/lib/comfyui";
  # User documents: input/, output/, user-profile/ and user-scripts/. Under
  # $HOME so home snapshots cover the only ComfyUI data a rebuild cannot
  # recreate.
  userDataDir = "/home/${user}/comfyui";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    # Loopback, for the openai-api shim. ComfyUI has NO authentication and
    # docker's DNAT bypasses networking.firewall, so network access goes
    # through the basic-authed traefik route at `publicHost`.
    BIND = "127.0.0.1";
    PORT = "8188";
    CLI_ARGS = "--fast";
    DATA_DIR = dataDir;
    USER_DATA_DIR = userDataDir;
    NETWORK = traefikCfg.network;
  };
in
{
  options.cyberfighter.features.ai.comfyui.server = {
    enable = lib.mkEnableOption "ComfyUI (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "comfyui.example.com";
      description = ''
        Hostname traefik routes to the container, behind chain-basic-auth
        (the shared htpasswd). Rendered into the compose labels.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        # compose.yaml requests the GPU via CDI unconditionally.
        assertion = config.cyberfighter.features.graphics.nvidia.containerToolkit;
        message = "cyberfighter.features.ai.comfyui.server needs cyberfighter.features.graphics.nvidia.containerToolkit = true (the compose file requests the GPU via CDI).";
      }
      {
        # The route, the network and the auth middleware all come from traefik.
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.ai.comfyui.server needs cyberfighter.features.traefik.enable = true.";
      }
    ];

    # Bind-mount targets, user-owned so no sudo is needed. `h +C`: CoW
    # fragments multi-gigabyte checkpoints. `Z` re-chowns what the container
    # creates as root; mode `-` keeps .safetensors non-executable.
    systemd.tmpfiles.rules = [
      "d ${dataDir} 0755 ${user} ${group} -"
      "h ${dataDir} - - - - +C"
      "d ${dataDir}/cache 0755 ${user} ${group} -"
      "d ${dataDir}/nodes 0755 ${user} ${group} -"
      "d ${dataDir}/models 0755 ${user} ${group} -"
      "Z ${dataDir}/models/models - ${user} ${group} -"

      "d ${userDataDir} 0755 ${user} ${group} -"
      "d ${userDataDir}/input 0755 ${user} ${group} -"
      "d ${userDataDir}/output 0755 ${user} ${group} -"
      "d ${userDataDir}/user-profile 0755 ${user} ${group} -"
      "d ${userDataDir}/user-scripts 0755 ${user} ${group} -"
      "Z ${userDataDir} - ${user} ${group} -"
    ];

    environment.etc."comfyui/compose.yaml".source = composeYaml;

    # chain-basic-auth: traefik's htpasswd gate is the only login in front
    # of arbitrary workflow execution.
    cyberfighter.features.traefik.routes.comfyui = {
      host = cfg.publicHost;
      port = 8188;
    };
    cyberfighter.features.traefik.claimedRoutes = [ "comfyui" ];

    # Boot-start only. Everything else (logs, pull, exec) is `comfyui-compose`.
    cyberfighter.features.compose.projects.comfyui = {
      description = "ComfyUI (docker compose)";
      files = [
        "/etc/comfyui/compose.yaml"
        "${traefikCfg.routeLabelFiles.comfyui}"
      ];
      networks = [ traefikCfg.network ];
      # Pulling a multi-gigabyte CUDA image on a cold start takes a while.
      timeout = "30min";
      restartTriggers = [ composeYaml ];
    };
  };
}
