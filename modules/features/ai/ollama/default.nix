# Ollama -- local OpenAI-compatible inference server, and nothing else: the
# agents point their base_url here. One server, many clients. The CUDA
# package variant is fixed: ollama-cuda is unfree, so cache.nixos.org has no
# build of it and `cyberfighter.nix` ships the nixos-cuda cache instead.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.ai.ollama;

  package = pkgs.ollama-cuda;

  # Created owned by the service user and, on btrfs, marked nodatacow:
  # multi-gigabyte GGUF blobs fragment badly under copy-on-write.
  modelsDir = "/var/lib/models";

  # Off-loopback only for containerised clients; the firewall rule keeps it
  # scoped to the bridge.
  listenHost = if cfg.exposeToContainers then "0.0.0.0" else "127.0.0.1";

  # "user/repo" without a prefix resolves against ollama.com, not HF -- the
  # easy mistake, surfacing only at runtime as "pull model manifest: file
  # does not exist".
  hasRegistryPrefix =
    m: lib.hasPrefix "hf.co/" m || lib.hasPrefix "huggingface.co/" m || !(lib.hasInfix "/" m);
  ambiguousModels = lib.filter (m: !hasRegistryPrefix m) cfg.models;
in
{
  options.cyberfighter.features.ai.ollama = {
    enable = lib.mkEnableOption "Ollama local inference server";

    models = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "qwen3-coder:30b-a3b-q4_K_M"
        "qwen3:4b"
      ];
      description = ''
        Models pulled once `ollama.service` is up, via
        `services.ollama.loadModels`. Tags must be exact -- a floating tag like
        `:30b` can silently change quantisation upstream, which moves your VRAM
        budget under you.
      '';
    };

    derivedModels = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      example = lib.literalExpression ''{ "team-small" = ./modelfiles/team-small.Modelfile; }'';
      description = ''
        Models created with `ollama create <name> -f <Modelfile>` (native
        format: https://docs.ollama.com/modelfile) once the server and the
        `models` pulls are up. The point is per-model overrides of
        server-wide settings, above all `PARAMETER num_ctx`. FROM a pulled
        model reuses its blobs.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 11434;
      description = "Listen port. The OpenAI-compatible surface is at /v1 on this port.";
    };

    exposeToContainers = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Bind 0.0.0.0 and open `port` on every bridge registered in
        `cyberfighter.features.docker.containerBridges` -- and only there.

        Needed for any client that runs in a container: inside one, 127.0.0.1
        is the container's own loopback, not the host, so a loopback-bound
        server is unreachable no matter what the client config says.

        This is not the same as `networking.firewall.allowedTCPPorts` -- that
        would expose an unauthenticated inference server to the whole LAN.
      '';
    };

    contextLength = lib.mkOption {
      type = lib.types.ints.positive;
      default = 32768;
      example = 65536;
      description = ''
        Context window every model is loaded with (OLLAMA_CONTEXT_LENGTH).
        The default matches upstream's, but set explicitly so it is typed and
        visible instead of an env var you have to remember exists.

        Server-wide, fixed at load time: Ollama never grows it to use spare
        VRAM, and the OpenAI-compatible /v1 endpoint has no way to request
        more per call -- a client sending a longer prompt just gets a 400.
        Models whose architecture supports less are clamped to their own max.

        KV cache cost scales with this. Overshooting does
        not fail loudly: Ollama silently offloads layers to CPU and tokens/sec
        falls off a cliff. After raising it, check `ollama ps` still reports
        100% GPU for the big models.
      '';
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = config.cyberfighter.features.graphics.nvidia.enable or false;
            message = ''
              cyberfighter.features.ai.ollama: the CUDA build needs
              cyberfighter.features.graphics.nvidia.enable = true, otherwise the
              NVIDIA userspace libraries are absent and Ollama silently falls
              back to CPU.
            '';
          }
        ];

        warnings = lib.optional (ambiguousModels != [ ]) ''
          cyberfighter.features.ai.ollama: these entries in `models` have a
          "user/repo" shape but no registry prefix, so Ollama will look them up
          in its own registry rather than on Hugging Face:

            ${lib.concatStringsSep "\n            " ambiguousModels}

          If they came from a Hugging Face URL, prefix them with "hf.co/".
          Note that only conversational LLMs belong here at all -- a diffusion
          text encoder or VAE is valid GGUF that Ollama can never execute.
        '';

        # A bad tag must not roll back the system: upstream pulls via xargs
        # (exit 123) with Restart=on-failure, so one failure would fail
        # activation AND the rollback, deadlocking deploys. 123 = success;
        # the error stays in the journal.
        systemd.services.ollama-model-loader.serviceConfig.SuccessExitStatus = [
          "0"
          "123"
        ];

        services.ollama = {
          enable = true;
          inherit package modelsDir;

          # A fixed service user, not the module's DynamicUser default: the
          # model store outlives the unit and has to have a stable owner.
          user = "ollama";
          group = "ollama";

          inherit (cfg) port;
          host = listenHost;
          loadModels = cfg.models;

          environmentVariables = {
            # "-1" would pin ~21GB forever and starve the GPU's day job; 30m
            # stays warm across an agent session, then hands the card back.
            OLLAMA_KEEP_ALIVE = "30m";
            # Without a second slot, every auxiliary-model call evicts the
            # primary and pays a multi-gigabyte reload.
            OLLAMA_MAX_LOADED_MODELS = "2";
            # KV cache scales with parallel slots.
            OLLAMA_NUM_PARALLEL = "1";
            OLLAMA_CONTEXT_LENGTH = toString cfg.contextLength;
            # Flash attention is required for KV cache quantisation; q8_0
            # roughly halves the cache against f16.
            OLLAMA_FLASH_ATTENTION = "1";
            OLLAMA_KV_CACHE_TYPE = "q8_0";
          };
        };

        # Read and manage the model store without sudo.
        users.users.${config.cyberfighter.system.username}.extraGroups = [ "ollama" ];

        # modelsDir is usually its own mount, so own the mountpoint; `+C` is
        # inherited, hence applied while the directory is still empty.
        systemd.tmpfiles.rules = [
          "d ${modelsDir} 2770 ollama ollama -"
          "h ${modelsDir} - - - - +C"
        ];
      }

      (lib.mkIf (cfg.derivedModels != { }) {
        systemd.services.ollama-derived-models = {
          description = "Create derived Ollama models from Modelfiles";
          # After the loader so FROM can reference pulled models; a pull
          # failure must not block this unit.
          after = [
            "ollama.service"
            "ollama-model-loader.service"
          ];
          requires = [ "ollama.service" ];
          wantedBy = [ "multi-user.target" ];

          # A Modelfile edit re-runs the creates (replace in place).
          restartTriggers = lib.attrValues cfg.derivedModels;

          environment.OLLAMA_HOST = "127.0.0.1:${toString cfg.port}";
          path = [
            package
            pkgs.coreutils
          ];

          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "ollama";
            Group = "ollama";
          };

          # Failures log but never fail the unit: a bad Modelfile must not
          # roll back a deploy (same trade as the loader's SuccessExitStatus).
          script = ''
            for _ in $(seq 60); do
              ollama list >/dev/null 2>&1 && break
              sleep 1
            done
            ${lib.concatStrings (
              lib.mapAttrsToList (name: modelfile: ''
                ollama create ${lib.escapeShellArg name} -f ${modelfile} \
                  || echo "ollama create ${name}: FAILED, see above" >&2
              '') cfg.derivedModels
            )}
          '';
        };
      })

      (lib.mkIf cfg.exposeToContainers {
        networking.firewall.interfaces =
          lib.genAttrs config.cyberfighter.features.docker.containerBridges
            (_: {
              allowedTCPPorts = [ cfg.port ];
            });
      })
    ]
  );
}
