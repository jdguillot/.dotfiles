# ryzn-server: gaming desktop + local inference host, dual-booting Windows.
{
  inputs,
  lib,
  pkgs,
  config,
  hostConfigs,
  ...
}:
{
  imports = [
    ../../modules
    inputs.nix-index-database.nixosModules.nix-index
    inputs.nix-citizen.nixosModules.default

    ./hardware-configuration.nix
    ./disk-config.nix
  ];

  cyberfighter = {
    system = {
      userDescription = "Jonathan Guillot";
      extraGroups = [ "docker" ];

      bootloader = {
        efiCanTouchVariables = true;
        # Secure Boot stays on for the Windows dual-boot; implies secureBoot.
        type = "lanzaboote";
      };
    };

    # CI builds every host into this store; collect mid-build rather than
    # run the disk out.
    nix = {
      minFree = "20G";
      maxFree = "60G";
    };

    packages = {
      extraPackages = [
        # `hf`, for gated GGUF repos `ollama pull` cannot reach (separate
        # auth): `hf download` then `ollama create -f Modelfile`.
        pkgs.python3Packages.huggingface-hub
        pkgs.mcp-nixos
      ];
    };

    nix.trustedUsers = [
      "root"
      "cyberfighter"
    ];

    features = {
      desktop = {
        environment = "plasma6";
        firefox = true;
      };

      ssh = {
        enable = true;
        passwordAuth = true;
        permitRootLogin = "no";
      };

      graphics = {
        enable = true;
        nvidia = {
          enable = true;
          # Suspend units + NVreg_PreserveVideoMemoryAllocations: without
          # them a resume kills UVM and Ollama silently degrades to CPU.
          # Sleep is also refused outright below.
          powerManagement = true;
          # Star Citizen's Vulkan renderer hits Device Lost within a minute
          # of the main menu on 595 (stable).
          driverBranch = "latest";
        };
      };

      sound.enable = true;
      fonts.enable = true;
      bluetooth.enable = true;

      # Opens 1714-1764 for the daemon that the cyberfighter home runs.
      kdeconnect.enable = true;

      gaming.enable = true;

      flatpak = {
        enable = true;
        browsers = true;
        extraPackages = [
          "com.discordapp.Discord"
          "com.heroicgameslauncher.hgl"
          "com.moonlight_stream.Moonlight"
        ];
      };

      # Game streaming to Moonlight clients. Native package with KMS capture:
      # no portal consent dialog, so it works unattended (see autoLogin below).
      sunshine = {
        enable = true;
        csrfAllowedOrigins = [
          "https://ryzn-server:47990"
        ];

        # Moonlight has no Guide button of its own, and this session is Big
        # Picture, where it is the way back out of a game. Holding
        # Back/Select for two seconds stands in for it.
        settings = {
          back_button_timeout = 2000;

          # The Steam Frame's Moonlight sends left clicks as touchscreen
          # taps, which Wine apps (the RSI Launcher) ignore. Disabled, Sunshine
          # turns pen/touch into ordinary mouse input for every client.
          native_pen_touch = "disabled";

          # Re-enter stream mode at full 4K on connect. No undo: stream mode
          # outlives the session until `stream-display off`.
          global_prep_cmd = builtins.toJSON [
            { do = "/run/current-system/sw/bin/stream-display on"; }
          ];
        };
      };

      # Web UI on the LAN (http://192.168.101.94:8384), login from sops
      # (applied over its REST API at boot).
      syncthing = {
        enable = true;
        guiAddress = "0.0.0.0:8384";
        openGuiFirewall = true;
        secrets = {
          guiUser = "syncthing-username";
          guiPassword = "syncthing-password";
        };
      };

      # Decrypts secrets/secrets.yaml with the host SSH key. Every module
      # declaring a name-style secret below depends on this.
      sops.enable = true;

      # CI for the dotfiles repo against this host's own /nix/store. Needs
      # the github-runner-pat sops secret (fine-grained, Administration RW).
      github-runner = {
        enable = true;
        url = "https://github.com/jdguillot/.dotfiles";
        count = 4;
        # cachix/attic push the closure; findutils supplies xargs. opencode
        # is the fix-up agent for the weekly update workflow and the writing
        # agent for the docs refresh (see .github/opencode/opencode.json;
        # mcp-nixos backs its `nixos` server). markdownlint is the advisory
        # gate on the docs refresh. deptui-agent is the kick after a green
        # build (ci.yml). git-crypt unlocks the build checkouts (ci.yml).
        # gawk, diffutils and util-linux cover the text tools the scripts use
        # beyond coreutils (awk, diff/cmp, column/flock); the job PATH has
        # nothing else.
        extraPackages = [
          pkgs.cachix
          pkgs.attic-client
          pkgs.findutils
          pkgs.git-crypt
          pkgs.gh
          pkgs.jq
          pkgs.markdownlint-cli
          pkgs.npins
          pkgs.opencode
          pkgs.mcp-nixos
          pkgs.curl
          pkgs.gawk
          pkgs.diffutils
          pkgs.util-linux
          config.services.deptui-agent.package
        ];
        # Control-socket access for that kick. It is the agent's whole
        # control surface (pause, cancel, approve too), but it names no
        # refs: nothing the runner can do here deploys anything the tag
        # would not.
        extraGroups = [ config.services.deptui-agent.group ];
      };

      tailscale = {
        enable = true;
        secrets.authKey = "tailscale-authkey";
        acceptRoutes = false;
        extraUpFlags = [
          "--ssh"
          # Control silently drops svc adverts from untagged nodes; the tag
          # needs tagOwners plus a Tailscale SSH rule (not autogroup:self).
          "--advertise-tags=tag:server"
        ];

        # Ollama over the tailnet. Also patches the serve unit, which
        # otherwise races a stopped backend on rebuild.
        serve = {
          enable = true;
          services.ollama = {
            endpoints."tcp:11434" = "tcp://127.0.0.1:11434";
            advertised = true;
          };
        };
      };

      ai.ollama = {
        enable = true;
        acceleration = "cuda";

        # Own SSD subvolume: load time is paid on every cold session.
        modelsDir = "/var/lib/models";

        models = [
          "qwen3.6:27b"
          "qwen3.6:35b"
          # Shared primary (hermes + litellm's team-coder): dense VLM, 256K
          # native. :27b-mtp-q4_K_M is the speculative-decoding variant,
          # worth benchmarking.
          "qwen3.8:27b-q4_K_M"
          # Base of the team-small derived model below.
          "qwen3.5:4b-q4_K_M"
        ];

        # Aux for hermes and litellm's team-small; context-capped so it
        # coexists with the 27B primary (see the Modelfile).
        derivedModels."team-small" = ./modelfiles/team-small.Modelfile;

        # Without a second slot, every auxiliary call evicts the large
        # primary and pays a full reload.
        maxLoadedModels = 2;

        # 32K bounced opencode (exceed_context_size_error). qwen3.5+ KV
        # caches are tiny (~2.1GiB/64K on the 27B), so 256K fits in ~24.4GiB
        # -- but that budgets ONE large model at a time.
        contextLength = 262144;

        # "-1" would pin ~21GB forever and starve Steam. 30m stays warm across
        # an agent session, then hands the card back.
        keepAlive = "30m";

        # Containers cannot reach 127.0.0.1 on the host. Binds 0.0.0.0 but
        # opens the port on docker0 only, never the LAN.
        exposeToContainers = true;

        groupMembers = [ "cyberfighter" ];

        # 2GiB left unallocated for Immich's ML container (~1.5GiB with its
        # CUDA context). Ollama fixes a model's GPU/CPU split at load time,
        # so without this the 27B gets offloaded whenever ML is resident.
        environmentVariables.OLLAMA_GPU_OVERHEAD = "2147483648";
      };

      # Team gateway for Ollama: per-user keys and model allowlist
      # (litellm-config.yaml), minted with `litellm-keys`. Hostname comes
      # from the litellm-env dotenv; the DNS-01 token must cover the team zone.
      ai.litellm = {
        enable = true;
        configFile = ./litellm-config.yaml;
        publicHost = "\${LITELLM_PUBLIC_HOST}";
      };

      # Agent org chart: Claude CEO from onboarding, OpenCode workers on
      # litellm's local models, each bound only the secrets it needs.
      # Hostname and secrets from paperclip-env; docs/MODULES.md.
      ai.paperclip = {
        enable = true;
        publicHost = "\${PAPERCLIP_PUBLIC_HOST}";
      };

      # Loopback publish for the openai-api shim; browser access goes through
      # traefik with basic auth. State under /var/lib/comfyui.
      ai.comfyui.server = {
        enable = true;
        publicHost = "comfyui.cyberfighter.space";
      };

      # Checkpoints, reproducible; hashes cross-checked against HF LFS oids.
      ai.comfyui = {
        enable = true;
        user = "cyberfighter";
        group = "users";

        # Needed by the gated text encoder below. Add `hf-token` to
        # secrets/secrets.yaml and declare sops.secrets."hf-token" first.
        # hfTokenFile = config.sops.secrets."hf-token".path;

        models = [
          {
            path = "checkpoints/flux1-schnell-fp8.safetensors";
            url = "https://huggingface.co/Comfy-Org/flux1-schnell/resolve/main/flux1-schnell-fp8.safetensors";
            sha256 = "ead426278b49030e9da5df862994f25ce94ab2ee4df38b556ddddb3db093bf72";
          }
          {
            path = "diffusion_models/flux-2-klein-9b-Q6_K.gguf";
            url = "https://huggingface.co/unsloth/FLUX.2-klein-9B-GGUF/resolve/main/flux-2-klein-9b-Q6_K.gguf";
            sha256 = "1cd667293607431e79c9e7e01ecf5c602bd00539c2c0f49d4817a62998b5fe98";
          }
          {
            path = "diffusion_models/flux1-schnell-Q4_K_S.gguf";
            url = "https://huggingface.co/city96/FLUX.1-schnell-gguf/resolve/main/flux1-schnell-Q4_K_S.gguf";
            sha256 = "4fd16477b3a5296d0cf722c4b92a9fd7f30d09ac7495826e4465d8de9c9fd973";
          }
          {
            # Gated repo -- needs hfTokenFile above.
            path = "text_encoders/flux2-klein-9b-uncensored-q4_k_m.gguf";
            url = "https://huggingface.co/ponpoke/flux2-klein-9b-uncensored-text-encoder/resolve/main/flux2-klein-9b-uncensored-q4_k_m.gguf";
            sha256 = "df33c8bef6f75c00dd282cd9850e2bf40afb363c6bbe464e977b225882550a14";
          }
          {
            path = "vae/flux2-vae.safetensors";
            url = "https://huggingface.co/Comfy-Org/flux2-dev/resolve/main/split_files/vae/flux2-vae.safetensors";
            sha256 = "d64f3a68e1cc4f9f4e29b6e0da38a0204fe9a49f2d4053f0ec1fa1ca02f9c4b5";
          }
        ];
      };

      # Image generation for Odysseus through the ComfyUI already here;
      # reachable from the registered container bridges only.
      ai.comfyui.openaiApi = {
        enable = true;
        exposeToContainers = true;
      };

      # A service in its own right: LAN at :8080, published by traefik at
      # search.cyberfighter.space, and it survives odysseus restarts --
      # Odysseus points here instead of running its bundled container.
      searxng = {
        enable = true;
        openFirewall = true;
        # Odysseus queries it from its compose bridge.
        exposeToContainers = true;
        # Stamped into the OpenSearch descriptor and image-proxy links.
        baseUrl = "https://search.cyberfighter.space/";
      };

      ai.odysseus = {
        enable = true;

        # Use searxng above rather than the bundled container. searxngInstance
        # derives from it; the module opens 8080 on the compose bridge.
        bundledSearxng = false;

        # Loopback only: all access goes through traefik over HTTPS, so the
        # login and session cookie never cross the LAN in cleartext.
        bind = "127.0.0.1";
        allowedOrigins = [
          # LAN URL (split-horizon) and the tunnel-forwarded team URL; the
          # private team values interpolate from the odysseus-env dotenv.
          "https://odysseus.cyberfighter.space"
          "\${ODYSSEUS_TEAM_ORIGIN}"
        ];
        extraEnv.SECURE_COOKIES = "true";

        # ODYSSEUS_TEAM_HOST / ODYSSEUS_TEAM_ORIGIN.
        secrets.envSecret = "odysseus-env";

        # Traefik reaches the container directly over this network.
        extraNetworks = [ "web" ];

        # Rendered from the traefik.routes.odysseus declaration below.
        labels = config.cyberfighter.features.traefik.routeLabels.odysseus;

        # ollamaBaseUrl derives from ai.ollama (exposeToContainers is on).

        # Container drops to this id; stateDir is owned by it.
        puid = 1000;
        pgid = 100;
      };

      # HTTPS in front of the containers; dashboard at
      # ryzn-server-traefik.cyberfighter.space. DNS-01 issuance, but every
      # routed subdomain still needs a DNS record at 192.168.101.94.
      traefik = {
        enable = true;
        dnsDomain = "cyberfighter.space";
        email = "cyberfighter@gmail.com";
        # DNS-01 token (Zone:Read + DNS:Edit) and dashboard htpasswd come
        # from the default secret names, shared with thkpd-pve1.

        routes = {
          # SearXNG runs natively, so it routes as a file-provider fragment.
          # chain-no-auth: already LAN-open; basic auth would break its use
          # as a browser search engine.
          searxng = {
            host = "search.cyberfighter.space";
            port = config.cyberfighter.features.searxng.port;
            auth = "none";
            backend = "host";
          };

          # split-horizon LAN and tunnel team URLs; each name gets its own
          # DNS-01 cert. chain-no-auth: Odysseus has its own login. Labels
          # render into ai.odysseus.labels above.
          odysseus = {
            host = "odysseus.cyberfighter.space";
            extraHosts = [ "\${ODYSSEUS_TEAM_HOST}" ];
            port = 7000;
            auth = "none";
            # On two networks -- pin the one traefik connects over.
            network = "web";
          };
        };

        # Odysseus' labels land on ai.odysseus.labels above; nothing else
        # observes that read, so the docker route says so here.
        claimedRoutes = [ "odysseus" ];

        # No raw ollama route: it has no auth. Team access goes through the
        # litellm container's labels; tailscale serve is the personal path.
      };

      # Outbound-only: Zero Trust routes the published hostnames to traefik
      # :443 behind Cloudflare Access; no inbound ports. The token (default
      # secret cloudflared-tunnel-token) runs the connector only.
      cloudflared.enable = true;

      # Unattended deploys: tracks this repo's `latest` tag, which CI moves
      # only after every host built, checked and reached the caches
      # (.github/workflows/ci.yml), then kicks both watches. Identity
      # is self-generated on first start (`deptui-agent pubkey` prints the
      # public half, which lives in the shared ssh.authorizedKeys).
      deptui-agent = {
        enable = true;

        # Kick endpoint for off-host callers (POST /kick, bearer token from
        # the deptui-agent-listen-token sops secret); CI runs on this host
        # and uses the control socket instead. Token-gated; a leaked token
        # can only trigger a poll of this already-watched repo.
        listen.enable = true;
        openFirewall = true;

        # Two watches so a self-deploy never restarts the agent mid-run
        # (alphabetical order would put ryzn-server first); persisted state
        # plus catch-up recover the self watch afterwards.
        watches =
          let
            repo = "https://github.com/jdguillot/.dotfiles";
            # skip_checks: this repo's CI matrix already builds every host's
            # closure. (Host-key policy needs nothing here: the upstream
            # module defaults the agent's ssh to accept-new, and pinned
            # fleet keys from hosts/default.nix take precedence.) A host
            # whose metadata says `deployMode = "boot"` gets the generation
            # as its next boot entry and nothing restarted.
            flagsFor =
              h:
              {
                skip_checks = true;
              }
              // lib.optionalAttrs ((h.deployMode or "switch") == "boot") { mode = "boot"; };
            # Every deployable host in hosts/default.nix, so registering a
            # host there registers it with the agent too.
            fleetHosts = lib.filterAttrs (
              name: h: h.deploy != null && name != config.networking.hostName
            ) hostConfigs;
            watch = hosts: {
              inherit repo hosts;
              tag = "latest";
              # Safety net only: CI kicks this watch as soon as the tag moves.
              cron = "0 2 1 * *"; # monthly, off-peak
              git_crypt_key_file = config.cyberfighter.features.deptui-agent.gitCryptKeyFile;
            };
          in
          {
            fleet = watch (lib.mapAttrs (_: flagsFor) fleetHosts);
            self = watch {
              ${config.networking.hostName} = flagsFor hostConfigs.${config.networking.hostName};
            };
          };
      };

      docker = {
        enable = true;
        enableOnBoot = true;
      };

      graphics.nvidia.containerToolkit = true;

      # CLIP/face/OCR inference for thkpd-pve1's Immich, on the 5090; only
      # that host may reach the (unauthenticated) port.
      immich.mlServer = {
        enable = true;
        device = "cuda";
        allowedClients = [ "192.168.101.39" ];
      };

    };
  };

  # Hermes runs as this user through Home Manager (home/cyberfighter). The
  # dotenv stays a host-key secret handed to the user; the user gateway
  # reads it at its next start.
  sops.secrets.hermes-env = {
    owner = config.cyberfighter.system.username;
    mode = "0400";
  };
  # The gateway is a user service: keep the manager up without a login.
  users.users.${config.cyberfighter.system.username}.linger = true;

  virtualisation.waydroid.enable = true; # For Android gaming

  # Never sleep: this box serves the tailnet, and a resume killed UVM once.
  # keepDisplayOn was not enough; refusing here makes logind report
  # CanSuspend=no, so Plasma stops offering the action.
  systemd.sleep.settings.Sleep = {
    AllowSuspend = false;
    AllowHibernation = false;
    AllowHybridSleep = false;
    AllowSuspendThenHibernate = false;
  };

  # This box is wired (enp13s0 carries the default route); the wifi radio is
  # redundant and shares the same subnet, so it only added a second default
  # route at a higher metric. Its DHCP lease took NM's full 45s timeout on
  # every boot, which held startup-complete and timed out
  # NetworkManager-wait-online -- and docker.service and cloudflared-tunnel
  # order after network-online.target. Unmanaged, not blacklisted: the card
  # stays available via `nmcli device set wlp12s0 managed yes`. Matched by
  # name so the Steam Frame's USB dongle (also rtw89) stays managed.
  networking.networkmanager.settings."device-wifi" = {
    match-device = "interface-name:wlp12s0";
    managed = false;
  };

  # Monitor on the 5090's DP-1, usually unattended; the session exists to host
  # Steam Remote Play, which cannot start a session of its own from the
  # client. So SDDM auto-logs-in at boot -- into Plasma, NOT the gamescope
  # session: gamescope's "Desktop PipeWire" capture publishes zeroed
  # (solid-green) frames on this NVIDIA host while KWin's compositor capture
  # carries real ones, so Remote Play only works under a real compositor.
  # The ~4-5GiB of VRAM idle Plasma holds on the 32GiB 5090 is accepted;
  # `systemctl stop display-manager` still frees the card for the models.
  # The Big Picture gamescope session stays installed (features.gaming) for
  # anyone who still wants it from the greeter.
  services.displayManager = {
    autoLogin = {
      enable = true;
      user = config.cyberfighter.system.username;
    };
    defaultSession = "plasma"; # KWin, Wayland
  };

  # Alternative streaming path: Sunshine's KMS capture reads the scanout
  # framebuffer (unaffected by the compositing stack) and gets real NVENC,
  # which the 32-bit Steam client cannot. The unit ships wantedBy
  # graphical-session.target, which Plasma reaches; it is rebound to the
  # user manager's default.target too, so a manually started gamescope
  # session (no graphical-session.target) also gets it. `wants` is cleared:
  # it would pull graphical-session.target up on a seat with no session.
  #
  # A Sunshine started before logind grants the seat's DRM ACL keeps
  # running with no display or encoder and never recovers, so the start
  # waits for one; a new Plasma session restarts it via partOf + wantedBy.
  systemd.user.services.sunshine = {
    wantedBy = lib.mkForce [
      "default.target"
      "graphical-session.target"
    ];
    wants = lib.mkForce [ ];
    serviceConfig.ExecStartPre = pkgs.writeShellScript "sunshine-wait-drm" ''
      for ((i = 0; i < 90; i++)); do
        for card in /dev/dri/card*; do
          [ -r "$card" ] && exit 0
        done
        ${pkgs.coreutils}/bin/sleep 1
      done
      echo "no readable /dev/dri/card* after 90s" >&2
      exit 1
    '';
  };

  # rtkit's default of 25 realtime threads per user is spent by PipeWire,
  # KWin and Sunshine before SteamVR starts, so the compositor and the
  # vrlink threads were denied realtime priority (visible as judder).
  security.rtkit.args = [
    "--threads-per-user-max=128"
    "--processes-per-user-max=64"
  ];

  # Steam's fossilize pre-caching is a poor trade here: it is CPU work, and
  # No Man's Sky alone carries a 9.7GB pipeline cache that five workers chew
  # through on six cores while the 5090 sits idle. With it off, the NVIDIA
  # driver's own shader cache does the job -- but its default is far too
  # small for games that size, and it had only grown to 16MB. Games inherit
  # this from Steam, which inherits it from the session.
  programs.steam.gamescopeSession.env.__GL_SHADER_DISK_CACHE_SIZE = "12884901888"; # 12GiB

  # gamescope's output mode is fixed off SteamOS, so it is pinned here rather
  # than negotiated per client. -O DP-1: card0 is the Raphael iGPU with
  # nothing attached, and only the 5090 has a connected connector.
  programs.steam.gamescopeSession.args = [
    "-O"
    "DP-1"
    "-W"
    "1920"
    "-H"
    "1080"
    "-r"
    "60"
  ];

  # ------------------------------------------------------- streaming output
  # A 4K output for streaming with no monitor attached: an HDMI dummy plug
  # in the 5090's HDMI-A-1. It replaced a kernel-forced EDID on that
  # connector, the suspected cause of Star Citizen's Vulkan Device Lost.
  #
  # Connector names are numbered across both GPUs in driver-registration
  # order, which races in stage 2. The softdep makes the 5090 register first
  # so HDMI-A-1 (and the monitor's DP-1) always name its connectors.
  #
  # cfg80211 regdom: under the default world domain (00) 6 GHz is disabled,
  # which the Steam Frame's USB Wi-Fi dongle needs.
  boot.extraModprobeConfig = ''
    softdep amdgpu pre: nvidia-drm
    options cfg80211 ieee80211_regdom=US
  '';

  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "stream-display";
      runtimeInputs = [
        pkgs.gnugrep
        pkgs.jq
        pkgs.kdePackages.libkscreen
      ];
      runtimeEnv = {
        VIRTUAL_OUTPUT = "HDMI-A-1";
        # Tried in order after an explicit or client-requested mode.
        MODES = "3840x2160@120 3840x2160@60";
        DESK_OUTPUT = "DP-1";
        DESK_MODE = "5120x1440@120";
        DESK_SCALE = "1";
      };
      text = builtins.readFile ./virtual-display/stream-display.sh;
    })
    # Global shortcut, so the desk can be recovered blind from the keyboard.
    # kglobalaccel reads the default key from this dir at session start, and
    # skips entries marked NoDisplay (the app menu never lists this dir).
    (pkgs.writeTextDir "share/kglobalaccel/stream-display.desktop" ''
      [Desktop Entry]
      Type=Application
      Name=Toggle stream display
      Exec=/run/current-system/sw/bin/stream-display toggle
      X-KDE-Shortcuts=Meta+Ctrl+Alt+D
    '')
    pkgs.iw
  ];

  # ------------------------------------------------------ Steam Frame dongle
  # The dongle (RTL8852CU, USB 28de:2432) uses the in-tree rtw89_8852cu
  # driver, which needs Linux 7.0+; 6.18 has no driver for it.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Boot into stream mode; only `stream-display off` hands the desk back.
  # Retried because KWin's output management can lag the unit's start.
  systemd.user.services.stream-display = {
    description = "Switch the Plasma session to the streaming output";
    wantedBy = [ "plasma-workspace.target" ];
    after = [ "plasma-kwin_wayland.service" ];
    unitConfig.ConditionUser = config.cyberfighter.system.username;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "/run/current-system/sw/bin/stream-display on";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };

  # --------------------------------------------------------------- storage
  # btrfs mount options are per-filesystem, so per-directory exceptions go on
  # the inode instead: `h` sets chattr flags that new files underneath inherit.
  systemd.tmpfiles.rules = [
    # overlay2 fragments badly under CoW.
    "h /var/lib/docker - - - - +C"

    # Steam libraries and bulk data, owned by the interactive user.
    "d /mnt/bulk/games 0755 cyberfighter users -"
    "d /mnt/puddlejumper 0755 cyberfighter users -"
    "d /mnt/bulk/data 0755 cyberfighter users -"

    # /var/lib/models and the ComfyUI mounts are owned by their modules.

    # Snapshot source and target. btrbk reaches the contents through sudo, so
    # the group bit is only for listing. Not world-readable: these hold /home.
    "d /.snapshots 0750 root btrbk -"
    "d /mnt/bulk/snapshots 0750 root btrbk -"
  ];

  fileSystems = {
    "/mnt/windows" = {
      device = "/dev/disk/by-uuid/10181624181608FC";
      fsType = "ntfs3";
      options = [
        "nofail"
        "uid=1000"
        "gid=100"
        "windows_names"
      ];
    };
  };

  # Snapshots: /home is the only thing a rebuild cannot recreate (ComfyUI
  # workflows included); everything else comes from git or upstream.
  services.btrbk = {
    # Keeps the nightly send off the disk holding the Steam library.
    ioSchedulingClass = "idle";
    niceness = 19;

    instances.ryzn = {
      onCalendar = "daily";
      settings = {
        timestamp_format = "long";
        snapshot_create = "onchange";

        # Shallow on SSD, deep on HDD (snapshots pin extents). `latest` is
        # the parent of the next incremental send -- load-bearing.
        snapshot_preserve_min = "latest";
        snapshot_preserve = "3d";

        target_preserve_min = "no";
        target_preserve = "14d 8w 6m";

        volume."/" = {
          snapshot_dir = ".snapshots";
          subvolume."home".target = "/mnt/bulk/snapshots";
        };
      };
    };
  };

  # btrfs only reports checksum errors it reads; the HDD sits idle for months.
  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [
      "/"
      "/mnt/bulk/data"
    ];
  };

  # ------------------------------------------------------- Logitech (HID++)
  # The nixpkgs module adds the package and its udev rules only. Its packaged
  # user unit sits in share/systemd/user, which systemd.packages skips, so
  # the agent's unit is mirrored here.
  programs.openlogi.enable = true;
  systemd.user.services.openlogi-agent = {
    description = "OpenLogi background agent (Logitech HID++ device control)";
    after = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = lib.getExe' config.programs.openlogi.package "openlogi-agent";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  # ------------------------------------------------------------ Star Citizen
  # nix-citizen is the LUG wiki's recommended NixOS install. The module also
  # sets vm.max_map_count, fs.file-max, the nofile limit, ntsync and the
  # joystick udev rules from the wiki's prerequisites.
  programs.rsi-launcher = {
    enable = true;
    # Off: rsi-launcher/wine-astral then come from the flake's own package
    # set, which its cachix serves; the overlay rebuilds wine locally.
    includeOverlay = false;
    # LUG Wine (the LUG wiki's recommended runner) instead of the default
    # wine-astral, which loses the Vulkan device at the main menu here.
    wine = inputs.nix-citizen.packages.${pkgs.stdenv.hostPlatform.system}.lug-wine-bin;
    # winex11 via XWayland: under the enforced Wayland driver no submitted
    # Vulkan work ever starts on the 5090, and SC reports Device Lost at the
    # main menu.
    enforceWaylandDrv = false;
    # VR: Wine's wineopenxr.so loads the host libopenxr_loader.so.1, which
    # the launcher's FHS sandbox does not ship, so the game finds no runtime.
    package = inputs.nix-citizen.packages.${pkgs.stdenv.hostPlatform.system}.rsi-launcher.override {
      extraLibs = p: [ p.openxr-loader ];
    };
  };

  nix.settings = {
    substituters = [ "https://nix-citizen.cachix.org" ];
    trusted-public-keys = [
      "nix-citizen.cachix.org-1:lPMkWc2X8XD4/7YPEEwXKKBg+SVbYTVrAaLA2wQTKCo="
    ];
  };

  # Absorbs spikes in RAM; the 16G swapfile stays as last-resort overflow.
  # 100% (zram-size = ram, zstd) is the LUG wiki's figure for 32GB running
  # Star Citizen; it is a cap on compressed swap, not a reservation.
  zramSwap = {
    enable = true;
    memoryPercent = 100;
  };

  # Aggressive on purpose: swapping to zram is cheap.
  boot.kernel.sysctl."vm.swappiness" = 180;

  # Windows drives; Fast Startup must stay DISABLED or the dirty NTFS
  # refuses read-write mounts (or corrupts).
  boot.supportedFilesystems.ntfs = true;
}
