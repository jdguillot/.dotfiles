{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.cyberfighter.features.tools.cargoSweep;
in
{
  options.cyberfighter.features.tools.cargoSweep = {
    enable = lib.mkEnableOption "scheduled cleanup of stale Rust build output (cargo-clean-all)";

  };

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.cargo-clean-all ];

    systemd.user.services.cargo-sweep = {
      Unit.Description = "Remove stale Cargo build artifacts";
      Service = {
        Type = "oneshot";
        # Removes a project's whole target/ once nothing in it was built for
        # 14 days; -y because the timer has no TTY to confirm on.
        ExecStart = [
          "${lib.getExe pkgs.cargo-clean-all} --keep-days 14 -y ${config.home.homeDirectory}/projects"
        ];
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };

    systemd.user.timers.cargo-sweep = {
      Unit.Description = "Scheduled cleanup of stale Cargo build artifacts";
      Timer = {
        OnCalendar = "weekly";
        # Catch up on runs missed while the machine (or WSL VM) was off.
        Persistent = true;
        RandomizedDelaySec = "1h";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
