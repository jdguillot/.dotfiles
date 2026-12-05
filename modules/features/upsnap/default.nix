{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.upsnap;
  traefikCfg = config.cyberfighter.features.traefik;

  # PocketBase data (SQLite); snapshotted before every start.
  stateDir = "/var/lib/upsnap";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    TZ = config.time.timeZone;
    PORT = toString cfg.port;
    SCAN_RANGE = cfg.scanRange;
    DNS = builtins.toJSON cfg.dns;
    STATE_DIR = stateDir;
  };
in
{
  options.cyberfighter.features.upsnap = {
    enable = lib.mkEnableOption "UpSnap Wake-on-LAN dashboard (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "upsnap.example.com";
      description = "Hostname traefik routes to the UI. The DNS record is yours to create.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8090;
      description = "Host port UpSnap listens on (host network). Reachable from docker bridges only, for traefik; not from the LAN.";
    };

    scanRange = lib.mkOption {
      type = lib.types.str;
      example = "192.168.1.0/24";
      description = "CIDR the device discovery scan covers.";
    };

    dns = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "DNS servers for resolving scanned devices' names; empty uses the host's.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.upsnap needs cyberfighter.features.traefik.enable = true.";
      }
    ];

    systemd.tmpfiles.rules = [ "v ${stateDir} 0700 root root -" ];

    environment.etc."upsnap/compose.yaml".source = composeYaml;

    # UpSnap has its own login, so no basic auth.
    cyberfighter.features.traefik.routes.upsnap = {
      host = cfg.publicHost;
      backend = "host";
      port = cfg.port;
      auth = "none";
    };

    cyberfighter.features.compose.projects.upsnap = {
      description = "UpSnap Wake-on-LAN dashboard (docker compose)";
      files = [ "/etc/upsnap/compose.yaml" ];
      snapshot.dir = stateDir;
      restartTriggers = [ composeYaml ];
    };

    # Traefik reaches the host port from its user-defined bridge (br-*),
    # whose name docker generates; the LAN stays shut out.
    networking.firewall.extraCommands = ''
      iptables -A nixos-fw -i br-+ -p tcp --dport ${toString cfg.port} -j nixos-fw-accept
    '';
  };
}
