# Frigate NVR as a compose project on a macvlan. config.yml is seeded once,
# then owned by Frigate. Docs: https://docs.frigate.video/
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:

let
  cfg = config.cyberfighter.features.frigate;
  sopsEnabled = config.cyberfighter.features.sops.enable or false;

  runtimeEnv = "/run/frigate/env";
  etcDir = "/etc/frigate";
  liveConfig = "${cfg.stateDir}/config/config.yml";
  parentDevice = "${utils.escapeSystemdPath "/sys/subsystem/net/devices/${cfg.network.parent}"}.device";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    SHM_SIZE = cfg.shmSize;
    TZ = config.time.timeZone;
    RENDER_DEVICE = cfg.renderDevice;
    STATE_DIR = cfg.stateDir;
    MEDIA_DIR = cfg.mediaDir;
    MEMORY = cfg.memory;
    ADDRESS = cfg.network.address;
    PARENT = cfg.network.parent;
    SUBNET = cfg.network.subnet;
    GATEWAY = cfg.network.gateway;
  };

  # YAML is a JSON superset.
  macOverride = pkgs.writeText "frigate-mac.yaml" (
    builtins.toJSON {
      services.frigate.networks.cam.mac_address = cfg.network.macAddress;
    }
  );

  scheme = if cfg.tls then "https" else "http";

  secretPath = lib.optionalString sopsEnabled config.sops.secrets.${cfg.secrets.envSecret}.path;

  prepare = pkgs.writeShellScript "frigate-prepare" ''
    set -euo pipefail
    umask 077
    ${pkgs.coreutils}/bin/install -m 0400 ${secretPath} ${runtimeEnv}
    # Seed only; never overwrite the live config.
    if [ ! -e ${liveConfig} ]; then
      ${pkgs.coreutils}/bin/install -m 0600 ${cfg.configFile} ${liveConfig}
    fi
  '';
in
{
  options.cyberfighter.features.frigate = {
    enable = lib.mkEnableOption "Frigate NVR (docker compose)";

    configFile = lib.mkOption {
      type = lib.types.path;
      example = lib.literalExpression "./frigate.yml";
      description = ''
        Seed for /config/config.yml, copied only when the live file is
        absent. Copied to the Nix store: {FRIGATE_*} placeholders only.
      '';
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/frigate";
      description = "Bound at /config (live config, database). Local disk; snapshotted before every start.";
    };

    mediaDir = lib.mkOption {
      type = lib.types.str;
      example = "/mnt/frigate/media";
      description = "Bound at /media/frigate; the unit requires this mount.";
    };

    renderDevice = lib.mkOption {
      type = lib.types.str;
      default = "/dev/dri/renderD128";
      example = "/dev/dri/by-path/pci-0000:00:02.0-render";
      description = ''
        Host render node, seen in the container as /dev/dri/renderD128.
        Prefer the by-path name on multi-GPU hosts.
      '';
    };

    memory = lib.mkOption {
      type = lib.types.str;
      default = "6g";
      description = "Container memory limit.";
    };

    shmSize = lib.mkOption {
      type = lib.types.str;
      default = "256mb";
      description = "Container /dev/shm; size with upstream's calculator.";
    };

    tls = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether Frigate serves TLS on 8971; sets the traefik backend scheme.
        Keep in step with `tls.enabled` in config.yml.
      '';
    };

    publicHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "frigate.example.com";
      description = "Hostname traefik routes to port 8971. Null: no route.";
    };

    network = {
      parent = lib.mkOption {
        type = lib.types.str;
        example = "vmbr0.30";
        description = "Host interface the macvlan attaches to.";
      };

      subnet = lib.mkOption {
        type = lib.types.str;
        example = "192.168.30.0/24";
        description = "Macvlan subnet.";
      };

      gateway = lib.mkOption {
        type = lib.types.str;
        example = "192.168.30.1";
        description = "Macvlan gateway.";
      };

      address = lib.mkOption {
        type = lib.types.str;
        example = "192.168.30.10";
        description = "Container's static address, outside any DHCP pool.";
      };

      macAddress = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "02:42:c0:a8:1e:0a";
        description = "Fixed MAC for the container. Null: docker picks one.";
      };
    };

    coral.enable = lib.mkEnableOption ''
      the Coral USB EdgeTPU (config.yml still needs an `edgetpu` detector)
    '';

    secrets = {
      envSecret = lib.mkOption {
        type = lib.types.str;
        default = "frigate-env";
        description = ''
          SOPS key holding a dotenv of FRIGATE_* variables. Single-quote
          values containing `$`.
        '';
      };

      sopsFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "SOPS file holding the secret. Null uses sops.defaultSopsFile.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = sopsEnabled;
        message = "cyberfighter.features.frigate: `secrets.envSecret` requires cyberfighter.features.sops.enable = true.";
      }
      {
        assertion = cfg.publicHost != null -> config.cyberfighter.features.traefik.enable;
        message = "cyberfighter.features.frigate.publicHost needs cyberfighter.features.traefik.enable = true.";
      }
    ];

    hardware.coral.usb.enable = lib.mkIf cfg.coral.enable true;

    # `v`: a btrfs subvolume, for the snapshot.
    systemd.tmpfiles.rules = [
      "v ${cfg.stateDir} 0700 root root -"
      "d ${cfg.stateDir}/config 0700 root root -"
    ];

    environment.etc = {
      "frigate/compose.yaml".source = composeYaml;
    }
    // lib.optionalAttrs cfg.coral.enable {
      "frigate/compose-coral.yaml".source = ./compose-coral.yaml;
    };

    # Frigate has its own login.
    cyberfighter.features.traefik.routes = lib.mkIf (cfg.publicHost != null) {
      frigate = {
        host = cfg.publicHost;
        backend = "url";
        url = "${scheme}://${cfg.network.address}:8971";
        auth = "none";
        rateLimit = false;
      };
    };

    cyberfighter.features.compose.projects.frigate = {
      description = "Frigate NVR (docker compose)";
      files = [
        "${etcDir}/compose.yaml"
      ]
      ++ lib.optional cfg.coral.enable "${etcDir}/compose-coral.yaml"
      ++ lib.optional (cfg.network.macAddress != null) "${macOverride}";
      inherit prepare;
      runtimeDirectory = "frigate";
      snapshot.dir = cfg.stateDir;
      timeout = "20min";
      # Not the seed: it only applies on first start.
      restartTriggers = [
        composeYaml
      ]
      ++ lib.optional cfg.coral.enable ./compose-coral.yaml
      ++ lib.optional (cfg.network.macAddress != null) macOverride;
    };

    # Docker refuses a macvlan whose parent link is missing.
    systemd.services.frigate = {
      unitConfig.RequiresMountsFor = [ cfg.mediaDir ];
      requires = [ parentDevice ];
      after = [ parentDevice ];
    };

    sops.secrets.${cfg.secrets.envSecret} = {
      mode = "0400";
      restartUnits = [ "frigate.service" ];
      sopsFile = lib.mkIf (cfg.secrets.sopsFile != null) cfg.secrets.sopsFile;
    };
  };
}
