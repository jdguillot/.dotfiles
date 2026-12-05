{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.forgejo;
  traefikCfg = config.cyberfighter.features.traefik;

  # data/ (repos, SQLite, packages) and runner/ (registration, cache);
  # snapshotted before every start.
  stateDir = "/var/lib/forgejo";

  composeYaml = pkgs.replaceVars ./compose.yaml {
    PUBLIC_HOST = cfg.publicHost;
    SSH_PORT = toString cfg.sshPort;
    DISABLE_REGISTRATION = lib.boolToString (!cfg.registration);
    STATE_DIR = stateDir;
    NETWORK = traefikCfg.network;
  };
in
{
  options.cyberfighter.features.forgejo = {
    enable = lib.mkEnableOption "Forgejo git forge and Actions runner (docker compose)";

    publicHost = lib.mkOption {
      type = lib.types.str;
      example = "git.example.com";
      description = "Hostname for the web UI, registry and clone URLs. The DNS record is yours to create.";
    };

    sshPort = lib.mkOption {
      type = lib.types.port;
      default = 2222;
      description = "Host port published for git over SSH, and advertised in clone URLs.";
    };

    registration = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Allow self-registration. Off once the admin account exists.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = traefikCfg.enable;
        message = "cyberfighter.features.forgejo needs cyberfighter.features.traefik.enable = true.";
      }
    ];

    # The container runs as uid 1000; ownership is set once at migration
    # or first start, not re-applied here.
    systemd.tmpfiles.rules = [
      "v ${stateDir} 0755 root root -"
      "d ${stateDir}/data 0755 - - -"
      "d ${stateDir}/runner 0700 root root -"
    ];

    environment.etc = {
      "forgejo/compose.yaml".source = composeYaml;
      "forgejo/runner.yml".source = ./runner.yml;
    };

    # Git clients and registry pushes carry their own auth and come in
    # bursts: no basic auth, no rate limit.
    cyberfighter.features.traefik.routes.forgejo = {
      host = cfg.publicHost;
      port = 3000;
      auth = "none";
      rateLimit = false;
    };
    cyberfighter.features.traefik.claimedRoutes = [ "forgejo" ];

    cyberfighter.features.compose.projects.forgejo = {
      description = "Forgejo git forge and Actions runner (docker compose)";
      files = [
        "/etc/forgejo/compose.yaml"
        "${traefikCfg.routeLabelFiles.forgejo}"
      ];
      networks = [ traefikCfg.network ];
      snapshot.dir = stateDir;
      restartTriggers = [
        composeYaml
        ./runner.yml
      ];
    };
  };
}
