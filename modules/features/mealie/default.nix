{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.mealie;
  traefikCfg = config.cyberfighter.features.traefik;

  # Bound at /app/data (SQLite DB, images, backups). Local disk, since
  # upstream warns SQLite corrupts on NAS storage; snapshotted before every start.
  stateDir = "/var/lib/mealie";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    TZ = config.time.timeZone;
    BASE_URL = "https://${cfg.publicHost}";
    STATE_DIR = stateDir;
    MEMORY = "1000m";
    NETWORK = traefikCfg.network;
  };
in
{
  options.cyberfighter.features.mealie = {
    enable = lib.mkEnableOption "Mealie recipe manager (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "mealie.example.com";
      description = "Hostname traefik routes to the UI; the only way in, as no port is published. Also Mealie's BASE_URL. The DNS record is yours to create.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.mealie needs cyberfighter.features.traefik.enable = true.";
      }
    ];

    # Ownership is left as found: the entrypoint chowns it to uid 911.
    systemd.tmpfiles.rules = [ "v ${stateDir} 0700 - - -" ];

    environment.etc."mealie/compose.yaml".source = composeYaml;

    # Mealie has its own login.
    cyberfighter.features.traefik.routes.mealie = {
      host = cfg.publicHost;
      port = 9000;
      auth = "none";
    };
    cyberfighter.features.traefik.claimedRoutes = [ "mealie" ];

    cyberfighter.features.compose.projects.mealie = {
      description = "Mealie recipe manager (docker compose)";
      files = [
        "/etc/mealie/compose.yaml"
        "${traefikCfg.routeLabelFiles.mealie}"
      ];
      networks = [ traefikCfg.network ];
      snapshot.dir = stateDir;
      restartTriggers = [ composeYaml ];
    };
  };
}
