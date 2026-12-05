{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.pihole;
  traefikCfg = config.cyberfighter.features.traefik;

  # etc-pihole/ (pihole.toml, gravity and query databases) and
  # etc-dnsmasq.d/; snapshotted before every start.
  stateDir = "/var/lib/pihole";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    TZ = config.time.timeZone;
    WEB_PORT = toString cfg.webPort;
    STATE_DIR = stateDir;
    NETWORK = traefikCfg.network;
  };
in
{
  options.cyberfighter.features.pihole = {
    enable = lib.mkEnableOption "Pi-hole DNS sinkhole (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "pihole.example.com";
      description = "Hostname traefik routes to the admin UI. The DNS record is yours to create.";
    };

    extraHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Further hostnames for the same admin UI.";
    };

    webPort = lib.mkOption {
      type = lib.types.port;
      default = 81;
      description = "Host port the admin UI is also published on, besides the traefik route.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.pihole needs cyberfighter.features.traefik.enable = true.";
      }
      {
        # Published :53 cannot coexist with resolved's stub listener.
        assertion = !config.services.resolved.enable;
        message = "cyberfighter.features.pihole publishes port 53; turn off systemd-resolved on this host.";
      }
    ];

    systemd.tmpfiles.rules = [ "v ${stateDir} 0755 root root -" ];

    environment.etc."pihole/compose.yaml".source = composeYaml;

    # Pi-hole has its own login.
    cyberfighter.features.traefik.routes.pihole = {
      host = cfg.publicHost;
      inherit (cfg) extraHosts;
      port = 80;
      auth = "none";
    };
    cyberfighter.features.traefik.claimedRoutes = [ "pihole" ];

    cyberfighter.features.compose.projects.pihole = {
      description = "Pi-hole DNS sinkhole (docker compose)";
      files = [
        "/etc/pihole/compose.yaml"
        "${traefikCfg.routeLabelFiles.pihole}"
      ];
      networks = [ traefikCfg.network ];
      snapshot.dir = stateDir;
      restartTriggers = [ composeYaml ];
    };
  };
}
