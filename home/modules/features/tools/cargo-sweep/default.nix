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
    enable = lib.mkEnableOption "scheduled cargo-sweep of stale Rust build output";

  };

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.cargo-sweep ];

    systemd.user.services.cargo-sweep = {
      Unit.Description = "Remove stale Cargo build artifacts";
      Service = {
        Type = "oneshot";
        # --time, not --installed: toolchains come from Nix, so rustup has none to report.
        # Artifacts unused for 14 days, anywhere under ~/projects.
        ExecStart = [
          "${lib.getExe pkgs.cargo-sweep} sweep --recursive --time 14 ${config.home.homeDirectory}/projects"
        ];
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };

    systemd.user.timers.cargo-sweep = {
      Unit.Description = "Scheduled cargo-sweep";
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
