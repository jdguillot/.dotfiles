# Localkit (local PetKit cloud) as a compose project on an IoT-VLAN macvlan:
# the app, its device MQTT broker and a Garage S3 store.
# Docs: https://localkit.io/
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:

let
  cfg = config.cyberfighter.features.localkit;
  traefikCfg = config.cyberfighter.features.traefik;
  sopsEnabled = config.cyberfighter.features.sops.enable or false;
  routed = cfg.publicHost != null;

  # SQLite DB, uploads, logs and Garage's data. Local disk; snapshotted
  # before every start.
  stateDir = "/var/lib/localkit";
  runtimeEnv = "/run/localkit/env";
  etcDir = "/etc/localkit";
  parentDevice = "${utils.escapeSystemdPath "/sys/subsystem/net/devices/${cfg.network.parent}"}.device";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    TZ = config.time.timeZone;
    STATE_DIR = stateDir;
    MEMORY = "1g";
    GARAGE_TOML = "${./garage.toml}";
    ADDRESS = cfg.network.address;
    PARENT = cfg.network.parent;
    SUBNET = cfg.network.subnet;
    GATEWAY = cfg.network.gateway;
    NETWORK = traefikCfg.network;
  };

  # YAML is a JSON superset.
  macOverride = pkgs.writeText "localkit-mac.yaml" (
    builtins.toJSON {
      services.localkit.networks.iot.mac_address = cfg.network.macAddress;
    }
  );

  secretPath = lib.optionalString sopsEnabled config.sops.secrets.${cfg.secrets.envSecret}.path;

  docker = "${config.virtualisation.docker.package}/bin/docker";

  prepare = pkgs.writeShellScript "localkit-prepare" (
    ''
      set -euo pipefail
      umask 077
      tmp=$(${pkgs.coreutils}/bin/mktemp ${runtimeEnv}.XXXXXX)
      ${pkgs.coreutils}/bin/cat ${secretPath} > "$tmp"
    ''
    # Trust traefik's X-Forwarded-* headers, or the panel builds http:// URLs
    # on its https page and the browser blocks them. Read live: docker picks
    # the network's subnet.
    + lib.optionalString routed ''
      subnets=$(${docker} network inspect ${traefikCfg.network} --format '{{range .IPAM.Config}}{{.Subnet}},{{end}}')
      printf '\nTRUSTED_PROXIES=%s\n' "$subnets" >> "$tmp"
    ''
    + ''
      ${pkgs.coreutils}/bin/chmod 0400 "$tmp"
      ${pkgs.coreutils}/bin/mv "$tmp" ${runtimeEnv}
    ''
  );
in
{
  options.cyberfighter.features.localkit = {
    enable = lib.mkEnableOption "Localkit, a local PetKit cloud for Home Assistant (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "localkit.example.com";
      description = "Hostname traefik routes to the admin UI. Null: no route. The DNS record is yours to create.";
    };

    network = {
      parent = lib.mkOption {
        type = lib.types.str;
        example = "vmbr0.40";
        description = "Host interface the macvlan attaches to: the devices' VLAN.";
      };

      subnet = lib.mkOption {
        type = lib.types.str;
        example = "192.168.40.0/24";
        description = "Macvlan subnet.";
      };

      gateway = lib.mkOption {
        type = lib.types.str;
        example = "192.168.40.1";
        description = "Macvlan gateway; the container's egress.";
      };

      address = lib.mkOption {
        type = lib.types.str;
        example = "192.168.40.66";
        description = ''
          Static address of both the app (HTTP, 80) and the broker
          (MQTT/TLS, 443). The devices' DNS overrides point here.
        '';
      };

      macAddress = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "02:4c:4b:28:00:42";
        description = "Fixed MAC for the container. Null: docker picks one.";
      };
    };

    secrets = {
      envSecret = lib.mkOption {
        type = lib.types.str;
        default = "localkit-env";
        description = ''
          SOPS key holding a dotenv with HOMEASSISTANT_HOST,
          HOMEASSISTANT_PORT, HOMEASSISTANT_AUTH_USERNAME,
          HOMEASSISTANT_AUTH_PASSWORD, LOCALKIT_S3_KEY, LOCALKIT_S3_SECRET and
          GARAGE_RPC_SECRET; optionally CAMERA_RTSP_USER and
          CAMERA_RTSP_PASSWORD. Single-quote values containing `$`.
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
        message = "cyberfighter.features.localkit: `secrets.envSecret` requires cyberfighter.features.sops.enable = true.";
      }
      {
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.localkit needs cyberfighter.features.traefik.enable = true (its docker network).";
      }
    ];

    # `v`: a btrfs subvolume, for the snapshot. The app runs as www-data (33).
    systemd.tmpfiles.rules = [
      "v ${stateDir} 0700 root root -"
      "d ${stateDir}/database 0750 33 33 -"
      "d ${stateDir}/app 0750 33 33 -"
      "d ${stateDir}/logs 0750 33 33 -"
      "d ${stateDir}/garage 0700 root root -"
      "d ${stateDir}/garage/meta 0700 root root -"
      "d ${stateDir}/garage/data 0700 root root -"
    ];

    environment.etc."localkit/compose.yaml".source = composeYaml;

    # Localkit has its own login.
    cyberfighter.features.traefik.routes = lib.mkIf routed {
      localkit = {
        host = cfg.publicHost;
        port = 80;
        auth = "none";
      };
    };
    cyberfighter.features.traefik.claimedRoutes = lib.optional routed "localkit";

    cyberfighter.features.compose.projects.localkit = {
      description = "Localkit (docker compose)";
      files = [
        "${etcDir}/compose.yaml"
      ]
      ++ lib.optional routed "${traefikCfg.routeLabelFiles.localkit}"
      ++ lib.optional (cfg.network.macAddress != null) "${macOverride}";
      envFile = runtimeEnv;
      networks = [ traefikCfg.network ];
      inherit prepare;
      runtimeDirectory = "localkit";
      snapshot.dir = stateDir;
      restartTriggers = [
        composeYaml
      ]
      ++ lib.optional (cfg.network.macAddress != null) macOverride;
    };

    # Docker refuses a macvlan whose parent link is missing.
    systemd.services.localkit = {
      requires = [ parentDevice ];
      after = [ parentDevice ];
    };

    sops.secrets.${cfg.secrets.envSecret} = {
      mode = "0400";
      restartUnits = [ "localkit.service" ];
      sopsFile = lib.mkIf (cfg.secrets.sopsFile != null) cfg.secrets.sopsFile;
    };
  };
}
