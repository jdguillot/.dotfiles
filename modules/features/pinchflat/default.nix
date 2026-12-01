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
  loginEnabled = cfg.secrets.envSecret != null;

  runtimeEnv = "/run/pinchflat/env";

  # Bound at /config (SQLite DB, yt-dlp config, cookies). Local disk;
  # snapshotted before every start.
  stateDir = "/var/lib/pinchflat";
  # Bound at /staging, where downloads complete before moving to
  # downloadsDir. Local disk, outside the snapshotted state.
  stagingDir = "/var/cache/pinchflat";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    TZ = config.time.timeZone;
    STATE_DIR = stateDir;
    STAGING_DIR = stagingDir;
    DOWNLOADS_DIR = cfg.downloadsDir;
    # yt-dlp workers and ffmpeg merges.
    MEMORY = "2g";
    NETWORK = traefikCfg.network;
  };

  secretPath = lib.optionalString (
    sopsEnabled && loginEnabled
  ) config.sops.secrets.${cfg.secrets.envSecret}.path;

  loginOverride = pkgs.writeText "pinchflat-login.yaml" (
    builtins.toJSON { services.pinchflat.env_file = [ runtimeEnv ]; }
  );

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

    downloadsDir = lib.mkOption {
      type = lib.types.str;
      example = "/mnt/media/downloads";
      description = "Bound at /downloads, the media library; the unit requires this mount. The container writes as root.";
    };

    secrets = {
      envSecret = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "pinchflat-env";
        description = ''
          SOPS key holding a dotenv with BASIC_AUTH_USERNAME and
          BASIC_AUTH_PASSWORD; single-quote values containing `$`. Null: no
          login, and anyone who reaches the route has full control.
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
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.pinchflat needs cyberfighter.features.traefik.enable = true.";
      }
      {
        assertion = loginEnabled -> sopsEnabled;
        message = "cyberfighter.features.pinchflat: `secrets.envSecret` requires cyberfighter.features.sops.enable = true.";
      }
    ];

    systemd.tmpfiles.rules = [
      "v ${stateDir} 0700 root root -"
      "d ${stagingDir} 0700 root root -"
    ];

    environment.etc."pinchflat/compose.yaml".source = composeYaml;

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
      ]
      ++ lib.optional loginEnabled "${loginOverride}";
      networks = [ traefikCfg.network ];
      prepare = lib.mkIf loginEnabled prepare;
      runtimeDirectory = lib.mkIf loginEnabled "pinchflat";
      snapshot.dir = stateDir;
      restartTriggers = [ composeYaml ] ++ lib.optional loginEnabled loginOverride;
    };

    systemd.services.pinchflat.unitConfig.RequiresMountsFor = [ cfg.downloadsDir ];

    sops.secrets = lib.mkIf loginEnabled {
      ${cfg.secrets.envSecret} = {
        mode = "0400";
        restartUnits = [ "pinchflat.service" ];
        sopsFile = lib.mkIf (cfg.secrets.sopsFile != null) cfg.secrets.sopsFile;
      };
    };
  };
}
