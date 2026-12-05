{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.homarr;
  traefikCfg = config.cyberfighter.features.traefik;

  runtimeEnv = "/run/homarr/env";
  # SQLite database and uploaded icons; snapshotted before every start.
  stateDir = "/var/lib/homarr";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    RUNTIME_ENV = runtimeEnv;
    STATE_DIR = stateDir;
    NETWORK = traefikCfg.network;
  };

  prepare = pkgs.writeShellScript "homarr-prepare" ''
    set -euo pipefail
    umask 077
    ${pkgs.coreutils}/bin/install -m 0400 \
      ${config.sops.secrets.${cfg.secrets.envSecret}.path} ${runtimeEnv}
  '';
in
{
  options.cyberfighter.features.homarr = {
    enable = lib.mkEnableOption "Homarr dashboard (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "homarr.example.com";
      description = "Hostname traefik routes to the UI. The DNS record is yours to create.";
    };

    secrets = {
      envSecret = lib.mkOption {
        type = lib.types.str;
        default = "homarr-env";
        description = "SOPS key holding a dotenv with SECRET_ENCRYPTION_KEY (64 hex chars, `openssl rand -hex 32`).";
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
        message = "cyberfighter.features.homarr needs cyberfighter.features.traefik.enable = true.";
      }
    ];

    # The image may run as a non-root uid: ownership is left as found.
    systemd.tmpfiles.rules = [ "v ${stateDir} 0755 - - -" ];

    environment.etc."homarr/compose.yaml".source = composeYaml;

    # Homarr has its own login.
    cyberfighter.features.traefik.routes.homarr = {
      host = cfg.publicHost;
      port = 7575;
      auth = "none";
    };
    cyberfighter.features.traefik.claimedRoutes = [ "homarr" ];

    cyberfighter.features.compose.projects.homarr = {
      description = "Homarr dashboard (docker compose)";
      files = [
        "/etc/homarr/compose.yaml"
        "${traefikCfg.routeLabelFiles.homarr}"
      ];
      networks = [ traefikCfg.network ];
      inherit prepare;
      runtimeDirectory = "homarr";
      snapshot.dir = stateDir;
      restartTriggers = [ composeYaml ];
    };

    sops.secrets.${cfg.secrets.envSecret} = {
      mode = "0400";
      restartUnits = [ "homarr.service" ];
      sopsFile = lib.mkIf (cfg.secrets.sopsFile != null) cfg.secrets.sopsFile;
    };
  };
}
