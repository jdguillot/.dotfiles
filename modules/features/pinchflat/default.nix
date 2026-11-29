# Pinchflat-ngx (YouTube downloader) as a compose project behind traefik.
# SQLite stays on local disk; finished downloads move to `downloadsDir`.
# Docs: https://github.com/TheBadFella/Pinchflat-NGX/wiki
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.pinchflat;
  traefikCfg = config.cyberfighter.features.traefik;
  sopsEnabled = config.cyberfighter.features.sops.enable or false;

  runtimeEnv = "/run/pinchflat/env";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    TZ = config.time.timeZone;
    STATE_DIR = cfg.stateDir;
    STAGING_DIR = cfg.stagingDir;
    DOWNLOADS_DIR = cfg.downloadsDir;
    MEMORY = cfg.memory;
    NETWORK = traefikCfg.network;
  };

  secretPath = lib.optionalString sopsEnabled config.sops.secrets.${cfg.secrets.envSecret}.path;

  prepare = pkgs.writeShellScript "pinchflat-prepare" ''
    set -euo pipefail
    umask 077
    ${pkgs.coreutils}/bin/install -m 0400 ${secretPath} ${runtimeEnv}
  '';
in
{
  options.cyberfighter.features.pinchflat = {
    enable = lib.mkEnableOption "Pinchflat-ngx YouTube downloader (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "pinchflat.example.com";
      description = "Hostname traefik routes to the UI; the only way in, as no port is published. The DNS record is yours to create.";
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/pinchflat";
      description = "Bound at /config (SQLite DB, yt-dlp config, cookies). Local disk; snapshotted before every start.";
    };

    stagingDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/cache/pinchflat";
      description = "Bound at /staging, where downloads complete before moving to downloadsDir. Local disk, outside the snapshotted stateDir.";
    };

    downloadsDir = lib.mkOption {
      type = lib.types.str;
      example = "/mnt/media/downloads";
      description = "Bound at /downloads, the media library; the unit requires this mount. The container writes as root.";
    };

    memory = lib.mkOption {
      type = lib.types.str;
      default = "2g";
      description = "Container memory limit (yt-dlp workers and ffmpeg merges).";
    };

    secrets = {
      envSecret = lib.mkOption {
        type = lib.types.str;
        default = "pinchflat-env";
        description = "SOPS key holding a dotenv with BASIC_AUTH_USERNAME and BASIC_AUTH_PASSWORD. Single-quote values containing `$`.";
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
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.pinchflat needs cyberfighter.features.traefik.enable = true.";
      }
      {
        assertion = sopsEnabled;
        message = "cyberfighter.features.pinchflat: `secrets.envSecret` requires cyberfighter.features.sops.enable = true.";
      }
    ];

    # `v`: a btrfs subvolume, for the snapshot.
    systemd.tmpfiles.rules = [
      "v ${cfg.stateDir} 0700 root root -"
      "d ${cfg.stagingDir} 0700 root root -"
    ];

    environment.etc."pinchflat/compose.yaml".source = composeYaml;

    # Pinchflat carries its own login; basic auth here would clobber it.
    cyberfighter.features.traefik.routes.pinchflat = {
      host = cfg.publicHost;
      port = 8945;
      auth = "none";
    };
    cyberfighter.features.traefik.claimedRoutes = [ "pinchflat" ];

    cyberfighter.features.compose.projects.pinchflat = {
      description = "Pinchflat-ngx YouTube downloader (docker compose)";
      files = [
        "/etc/pinchflat/compose.yaml"
        "${traefikCfg.routeLabelFiles.pinchflat}"
      ];
      networks = [ traefikCfg.network ];
      inherit prepare;
      runtimeDirectory = "pinchflat";
      snapshot.dir = cfg.stateDir;
      restartTriggers = [ composeYaml ];
    };

    systemd.services.pinchflat.unitConfig.RequiresMountsFor = [ cfg.downloadsDir ];

    sops.secrets.${cfg.secrets.envSecret} = {
      mode = "0400";
      restartUnits = [ "pinchflat.service" ];
      sopsFile = lib.mkIf (cfg.secrets.sopsFile != null) cfg.secrets.sopsFile;
    };
  };
}
