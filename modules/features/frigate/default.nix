# Frigate -- NVR with object detection as a compose project. The container's
# only interface is a macvlan on the camera VLAN: the host cannot reach its
# own macvlan children, so every client (traefik included, by way of the
# host's LAN address) is admitted or refused by the router, not by this host.
#
# config.yml is host-local and seeded: copied into stateDir only while none
# exists, after which Frigate owns it (UI editor, mask/zone saves, its own
# version migrations). The seed lands in the world-readable store, so it may
# carry {FRIGATE_*} placeholders only; the values come from the SOPS dotenv.
# Docs: https://docs.frigate.video/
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

  # A fixed MAC keeps the router's ARP entry and any static mapping valid
  # across container recreates. YAML is a JSON superset.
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
    # Seed only: an existing config is Frigate's, edits included.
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
        absent; later changes here do not reach a running install (move the
        live file aside to re-seed). Must hold {FRIGATE_*} placeholders, never
        credentials or camera addresses: it is copied to the Nix store.
      '';
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/frigate";
      description = "Local disk bound at /config: the live config.yml, frigate.db (SQLite; never on NFS) and the model cache. A btrfs subvolume, snapshotted before every start.";
    };

    mediaDir = lib.mkOption {
      type = lib.types.str;
      example = "/mnt/frigate/media";
      description = "Bound at /media/frigate: recordings, clips, exports. Meant to be a NAS mount; the unit orders after it via RequiresMountsFor.";
    };

    renderDevice = lib.mkOption {
      type = lib.types.str;
      default = "/dev/dri/renderD128";
      example = "/dev/dri/by-path/pci-0000:00:02.0-render";
      description = ''
        Host render node handed to the container as /dev/dri/renderD128, for
        VAAPI decode and the OpenVINO GPU detector. On a host with more than
        one GPU use the by-path name: renderD numbers follow driver probe
        order and can swap between boots.
      '';
    };

    memory = lib.mkOption {
      type = lib.types.str;
      default = "6g";
      description = "cgroup memory limit for the container (a ceiling, not a reservation).";
    };

    shmSize = lib.mkOption {
      type = lib.types.str;
      default = "256mb";
      description = "Container /dev/shm. Size it with upstream's calculator (frame buffers per camera at detect resolution, plus ~50 MB); Frigate checks it at startup.";
    };

    tls = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether Frigate serves TLS on 8971 (its default, `tls.enabled` in
        config.yml -- keep the two in step). It sets the scheme of the
        traefik backend URL; traefik skips verifying the self-signed cert.
        On by default because traefik's hop to the container crosses the
        router.
      '';
    };

    publicHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "frigate.example.com";
      description = "Hostname traefik routes to Frigate's authenticated port (8971). Null: no route. The router must admit this host's LAN address to the container on 8971; the DNS record is yours to create.";
    };

    network = {
      parent = lib.mkOption {
        type = lib.types.str;
        example = "vmbr0.30";
        description = "Host interface the macvlan hangs off: the camera VLAN's link. Give it no address, so the host itself stays off that VLAN.";
      };

      subnet = lib.mkOption {
        type = lib.types.str;
        example = "192.168.30.0/24";
        description = "The camera VLAN's subnet.";
      };

      gateway = lib.mkOption {
        type = lib.types.str;
        example = "192.168.30.1";
        description = "The camera VLAN's router: the container's only way to other VLANs (MQTT broker, cameras elsewhere).";
      };

      address = lib.mkOption {
        type = lib.types.str;
        example = "192.168.30.10";
        description = "The container's static address. Outside the router's DHCP pool: docker's IPAM knows nothing of other hosts on the VLAN.";
      };

      macAddress = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "02:42:c0:a8:1e:0a";
        description = "Fixed MAC for the container (locally administered). Null lets docker generate one per container create.";
      };
    };

    coral.enable = lib.mkEnableOption ''
      the Coral USB EdgeTPU: binds /dev/bus/usb into the container and adds
      the host udev rules. config.yml still needs an `edgetpu` detector
    '';

    secrets = {
      envSecret = lib.mkOption {
        type = lib.types.str;
        default = "frigate-env";
        description = ''
          Key in the SOPS file holding a dotenv blob of FRIGATE_* variables
          (MQTT, per-camera credentials and hosts, FRIGATE_JWT_SECRET). Compose
          reads it as an env_file and interpolates `$` in values, so quote a
          value containing `$` in single quotes.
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

    # `v`: a btrfs subvolume where the filesystem allows, for the snapshot.
    systemd.tmpfiles.rules = [
      "v ${cfg.stateDir} 0700 root root -"
      "d ${cfg.stateDir}/config 0700 root root -"
    ];

    # Store symlinks resolved at container-create; restartTriggers
    # recreate the container on a repoint.
    environment.etc = {
      "frigate/compose.yaml".source = composeYaml;
    }
    // lib.optionalAttrs cfg.coral.enable {
      "frigate/compose-coral.yaml".source = ./compose-coral.yaml;
    };

    # Frigate carries its own login; basic auth would clobber its
    # Authorization header. The UI is a burst of thumbnails and segments.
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
      # frigate.db and the live config: the rollback for a bump whose
      # migration went wrong, or a UI edit that broke the config.
      snapshot.dir = cfg.stateDir;
      # The image is ~1.5 GB.
      timeout = "20min";
      # Not the seed: it only matters while no live config exists.
      restartTriggers = [
        composeYaml
      ]
      ++ lib.optional cfg.coral.enable ./compose-coral.yaml
      ++ lib.optional (cfg.network.macAddress != null) macOverride;
    };

    # The media mount must be there before compose binds it, or recordings
    # fill the root filesystem under the mountpoint.
    # Compose creates the macvlan at `up`, and docker refuses a missing
    # parent: wait for the VLAN link rather than burn the start limit.
    systemd.services.frigate = {
      unitConfig.RequiresMountsFor = [ cfg.mediaDir ];
      requires = [ parentDevice ];
      after = [ parentDevice ];
    };

    sops.secrets.${cfg.secrets.envSecret} = {
      mode = "0400";
      # prepare re-stages the dotenv only when the unit starts.
      restartUnits = [ "frigate.service" ];
      sopsFile = lib.mkIf (cfg.secrets.sopsFile != null) cfg.secrets.sopsFile;
    };
  };
}
