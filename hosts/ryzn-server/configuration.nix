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

    ./hardware-configuration.nix
    ./disk-config.nix
  ];

  cyberfighter = {
    system = {
      extraGroups = [ "docker" ];

      # Secure Boot stays on for the Windows dual-boot; implies secureBoot.
      bootloader.type = "lanzaboote";
    };

    packages = {
      extraPackages = [
        # `hf`, for gated GGUF repos `ollama pull` cannot reach (separate
        # auth): `hf download` then `ollama create -f Modelfile`.
        pkgs.python3Packages.huggingface-hub
        pkgs.mcp-nixos
      ];
    };

    features = {
      desktop.environment = "plasma6";

      ssh.enable = true;

      graphics = {
        enable = true;
        nvidia = {
          enable = true;
          # Suspend units + NVreg_PreserveVideoMemoryAllocations: without
          # them a resume kills UVM and Ollama silently degrades to CPU.
          # Sleep is also refused outright below.
          powerManagement = true;
          # Newest of production/feature: 595 production has a Vulkan
          # device-lost regression, and this box games and streams via Proton.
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
          # taps, which Wine apps ignore. Disabled, Sunshine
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
          pkgs.tack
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
      };

      ai.ollama = {
        enable = true;

        # Stored under /var/lib/models, an SSD subvolume of its own: load
        # time is paid on every cold session.
        models = [
          "qwen3.6:27b"
          "qwen3.6:35b"
          # CI scans and direct-Ollama tools.
          "qwen3.8:27b-q4_K_M"
          # crush/tmuxai small model.
          "qwen3.5:4b-q4_K_M"
        ];

        # 32K bounced opencode (exceed_context_size_error).
        contextLength = 262144;

        # Containers cannot reach 127.0.0.1 on the host. Binds 0.0.0.0 but
        # opens the port on docker0 only, never the LAN.
        exposeToContainers = true;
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

        # Use searxng above rather than the bundled container; the module
        # points SEARXNG_INSTANCE at it and opens 8080 on the compose bridge.
        bundledSearxng = false;

        # The UI is published on loopback only: all access goes through
        # traefik over HTTPS, so the login and session cookie never cross the
        # LAN in cleartext.
        allowedOrigins = [
          # LAN URL (split-horizon) and the tunnel-forwarded team URL; the
          # private team values interpolate from the odysseus-env dotenv.
          "https://odysseus.cyberfighter.space"
          "\${ODYSSEUS_TEAM_ORIGIN}"
        ];
        extraEnv.SECURE_COOKIES = "true";

        # ODYSSEUS_TEAM_HOST / ODYSSEUS_TEAM_ORIGIN come from the odysseus-env
        # sops dotenv.

        # Traefik reaches the container directly over this network.
        extraNetworks = [ "web" ];

        # Rendered from the traefik.routes.odysseus declaration below.
        labels = config.cyberfighter.features.traefik.routeLabels.odysseus;

        # OLLAMA_BASE_URL derives from ai.ollama (exposeToContainers is on).
      };

      # HTTPS in front of the containers; dashboard at
      # ryzn-server-traefik.cyberfighter.space. DNS-01 issuance, but every
      # routed subdomain still needs a DNS record at 192.168.101.94.
      traefik = {
        enable = true;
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

          # Hermes webapp, a native unit binding 0.0.0.0:9120 (see
          # hermes-config.yaml). chain-no-auth: the webapp serves its own
          # sign-in gate (dashboard.basic_auth), so traefik adds none.
          hermes = {
            host = "hermes.cyberfighter.space";
            port = 9120;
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

      docker.enable = true;

      graphics.nvidia.containerToolkit = true;

      # CLIP/face/OCR inference for thkpd-pve1's Immich, on the 5090; only
      # that host may reach the (unauthenticated) port.
      immich.mlServer = {
        enable = true;
        allowedClients = [ "192.168.101.39" ];
      };

    };
  };

  services.openssh.settings.PermitRootLogin = "no";

  # The deptui-agent kick listener (7337); a leaked token can only trigger
  # a poll of the already-watched repo.
  services.deptui-agent.openFirewall = true;

  # Ollama over the tailnet. The tailscale module makes the serve unit
  # wait for the backend, which it otherwise races on rebuild.
  services.tailscale.serve = {
    enable = true;
    services.ollama = {
      endpoints."tcp:11434" = "tcp://127.0.0.1:11434";
      advertised = true;
    };
  };

  # CI builds every host into this store; collect mid-build rather than
  # run the disk out. Only dead store paths are reclaimable.
  nix.settings = {
    min-free = "20G";
    max-free = "60G";
  };

  # The Hermes webapp is a Home Manager service, so its port cannot be opened
  # from the hermes module; traefik reaches it on the `web` bridge, and
  # container-to-host traffic traverses INPUT, so the hole belongs here. The
  # bridge name is pinned by cyberfighter.features.docker (br-web).
  networking.firewall.interfaces.br-web.allowedTCPPorts = [ 9120 ];

  # Hermes runs as this user through Home Manager (home/cyberfighter). The
  # dotenv stays a host-key secret handed to the user; the user gateway
  # reads it at its next start.
  sops.secrets.hermes-env = {
    owner = config.cyberfighter.system.username;
    mode = "0400";
  };
  users.users.${config.cyberfighter.system.username} = {
    description = "Jonathan Guillot";
    # The gateway is a user service: keep the manager up without a login.
    linger = true;
  };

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
  # in the 5090's HDMI-A-1.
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

    # /var/lib/models is owned by its module.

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

  # Snapshots: /home is the only thing a rebuild cannot recreate; everything
  # else comes from git or upstream.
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

  # Absorbs spikes in RAM; the 16G swapfile stays as last-resort overflow.
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # Aggressive on purpose: swapping to zram is cheap.
  boot.kernel.sysctl."vm.swappiness" = 180;

  # Windows drives; Fast Startup must stay DISABLED or the dirty NTFS
  # refuses read-write mounts (or corrupts).
  boot.supportedFilesystems.ntfs = true;
}
