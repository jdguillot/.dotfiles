# OpenAI images API in front of ComfyUI: bridges POST /v1/images/generations
# to ComfyUI's POST /prompt via ./comfyui-openai-shim.py (stdlib-only, a
# native systemd unit -- stateless, and no second copy of the weights).
# Tradeoff: a graph is flattened to prompt-in/image-out; one workflow file
# per exposed model buys the expressiveness back.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.ai.comfyui.openaiApi;

  # Bind wide only for containers; exposure scoped by per-bridge holes.
  listenHost = if cfg.exposeToContainers then "0.0.0.0" else "127.0.0.1";
  # Serves /v1/models, /v1/images/generations and /health.
  port = 7860;

  # Exposed models, as model id -> ComfyUI graph in API format ("Save (API
  # Format)"), ending in SaveImage. Inputs equal to "%PROMPT%", "%NEGATIVE%",
  # "%SEED%", "%WIDTH%", "%HEIGHT%" or "%BATCH%" are substituted.
  workflows = {
    flux1-schnell = ./workflows/flux1-schnell.json;
  };

  # Explicit interpreter rather than patchShebangs: the unit runs under
  # DynamicUser with no inherited PATH, so /usr/bin/env has nothing to find.
  shim = pkgs.runCommand "comfyui-openai-shim" { } ''
    mkdir -p $out/bin
    substitute ${./comfyui-openai-shim.py} $out/bin/comfyui-openai-shim \
      --replace-fail '#!/usr/bin/env python3' '#!${pkgs.python3}/bin/python3'
    chmod +x $out/bin/comfyui-openai-shim
  '';

  workflowDir = pkgs.linkFarm "comfyui-openai-workflows" (
    lib.mapAttrsToList (name: path: {
      name = "${name}.json";
      inherit path;
    }) workflows
  );
in
{
  options.cyberfighter.features.ai.comfyui.openaiApi = {
    enable = lib.mkEnableOption "OpenAI images API in front of ComfyUI";

    exposeToContainers = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Bind 0.0.0.0 and open the port (7860) on every bridge registered in
        `cyberfighter.features.docker.containerBridges`, for containerised
        clients. Not `allowedTCPPorts` -- that would put an unauthenticated
        image generator on the LAN.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.comfyui-openai-shim = {
      description = "OpenAI images API for ComfyUI";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        ExecStart = lib.concatStringsSep " " [
          "${shim}/bin/comfyui-openai-shim"
          "--listen ${listenHost}"
          "--port ${toString port}"
          # Loopback: the shim runs on the host, next to ComfyUI.
          "--comfyui http://127.0.0.1:8188"
          "--workflows ${workflowDir}"
          # Generous: the first request after a cold start pays the
          # checkpoint load before it samples anything.
          "--timeout 600"
          # Releases the checkpoint from VRAM after every run. Otherwise a
          # 17GB Flux checkpoint stays resident and Ollama, sharing the
          # card, cannot load its model.
          "--free-after-run"
        ];

        # Stateless translator: no user, no writable path, nothing to persist.
        DynamicUser = true;
        Restart = "on-failure";
        RestartSec = 5;

        NoNewPrivileges = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
        ];
        SystemCallFilter = [ "@system-service" ];
      };
    };

    networking.firewall.interfaces = lib.mkIf cfg.exposeToContainers (
      lib.genAttrs config.cyberfighter.features.docker.containerBridges (_: {
        allowedTCPPorts = [ port ];
      })
    );
  };
}
