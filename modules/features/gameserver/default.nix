{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.gameserver;
  ludusaviStateDir = "/var/lib/gameserver-ludusavi";
  ludusaviConfigPath = "${ludusaviStateDir}/config.yaml";
  ludusaviBackupPath = "${ludusaviStateDir}/backup";
  ludusaviConfigFile = (pkgs.formats.yaml { }).generate "gameserver-ludusavi-config.yaml" {
    manifest.enable = true;
    backup = {
      path = ludusaviBackupPath;
      retention = {
        differential = 5;
        full = 2;
      };
    };
    restore.path = ludusaviBackupPath;
    roots = cfg.ludusavi.roots;
    customGames = cfg.ludusavi.customGames;
  };
  ludusaviGamesArgs = lib.escapeShellArgs cfg.ludusavi.games;
in
{
  imports = [
    ./astroneer/default.nix
    ./playit/default.nix
  ];

  options.cyberfighter.features.gameserver = {
    enable = lib.mkEnableOption "Game server host infrastructure";

    ludusavi = {
      enable = lib.mkEnableOption "scheduled Ludusavi backups for game servers";

      games = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Specific Ludusavi game names to back up; empty means all detected games";
      };

      roots = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
        description = "Additional Ludusavi root entries to include in the generated config";
      };

      customGames = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
        description = "Custom Ludusavi game entries to include in the generated config";
      };
    };
  };

  # Gate all sub-modules behind the top-level enable flag
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      (lib.mkIf cfg.ludusavi.enable {
        system.activationScripts.gameserver-ludusavi-config = lib.stringAfter [ "var" ] ''
          mkdir -p "${ludusaviStateDir}" "${ludusaviBackupPath}"
          install -m 0644 ${ludusaviConfigFile} "${ludusaviConfigPath}"
        '';

        systemd.services.gameserver-ludusavi-backup = {
          description = "Back up game server saves with Ludusavi";

          preStart = ''
            mkdir -p "${ludusaviStateDir}" "${ludusaviBackupPath}"
            install -m 0644 ${ludusaviConfigFile} "${ludusaviConfigPath}"
          '';

          serviceConfig = {
            Type = "oneshot";
            StateDirectory = "gameserver-ludusavi";
            WorkingDirectory = ludusaviStateDir;
            ExecStart = "${pkgs.ludusavi}/bin/ludusavi --config ${ludusaviStateDir} --no-manifest-update backup --force${
              lib.optionalString (cfg.ludusavi.games != [ ]) " ${ludusaviGamesArgs}"
            }";
          };
        };

        systemd.timers.gameserver-ludusavi-backup = {
          description = "Run game server Ludusavi backups on a schedule";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* 00,12:00:00";
            Persistent = true;
          };
        };
      })
    ]
  );
}
