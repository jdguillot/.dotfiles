{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.zigbee2mqtt;
  traefikCfg = config.cyberfighter.features.traefik;

  # configuration.yaml, device database, coordinator backup; snapshotted
  # before every start.
  stateDir = "/var/lib/zigbee2mqtt";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    TZ = config.time.timeZone;
    ADAPTER = cfg.adapter;
    FRONTEND_PORT = toString cfg.frontendPort;
    STATE_DIR = stateDir;
    NETWORK = traefikCfg.network;
  };
in
{
  options.cyberfighter.features.zigbee2mqtt = {
    enable = lib.mkEnableOption "Zigbee2MQTT bridge (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "zigbee.example.com";
      description = "Hostname traefik routes to the frontend. The DNS record is yours to create.";
    };

    adapter = lib.mkOption {
      type = lib.types.str;
      example = "/dev/serial/by-id/usb-Nabu_Casa_ZBT-2_0123456789AB-if00";
      description = "Coordinator serial device on the host, by-id so it survives re-enumeration; seen as /dev/ttyUSB0 in the container.";
    };

    frontendPort = lib.mkOption {
      type = lib.types.port;
      default = 8085;
      description = "Host port the frontend is also published on, besides the traefik route.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.zigbee2mqtt needs cyberfighter.features.traefik.enable = true.";
      }
    ];

    # The image may run as a non-root uid: ownership is left as found.
    systemd.tmpfiles.rules = [ "v ${stateDir} 0755 - - -" ];

    environment.etc."zigbee2mqtt/compose.yaml".source = composeYaml;

    cyberfighter.features.traefik.routes.zigbee2mqtt = {
      host = cfg.publicHost;
      port = 8080;
      # No login of its own unless frontend.auth_token is set in
      # configuration.yaml; the published frontendPort bypasses traefik.
      auth = "none";
    };
    cyberfighter.features.traefik.claimedRoutes = [ "zigbee2mqtt" ];

    cyberfighter.features.compose.projects.zigbee2mqtt = {
      description = "Zigbee2MQTT bridge (docker compose)";
      files = [
        "/etc/zigbee2mqtt/compose.yaml"
        "${traefikCfg.routeLabelFiles.zigbee2mqtt}"
      ];
      networks = [ traefikCfg.network ];
      snapshot.dir = stateDir;
      restartTriggers = [ composeYaml ];
    };
  };
}
