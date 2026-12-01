{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.kdeconnect;
in
{
  options.cyberfighter.features.kdeconnect = {
    enable = lib.mkEnableOption "KDE Connect phone/desktop pairing";
  };

  config = lib.mkIf cfg.enable {
    # kdeconnectd is normally D-Bus activated; the Home Manager module runs
    # it as a graphical-session.target unit instead so it is up before the
    # phone tries to reach it.
    # No kdeconnect-indicator: the DMS dankKDEConnect plugin already
    # surfaces devices in the bar.
    services.kdeconnect.enable = true;

    # kdeconnectd needs a display to talk to; on a seat that has none -- a
    # gamescope Steam session, say -- it aborts at startup, and graphical-
    # session.target is reachable there all the same (Sunshine's unit alone
    # pulls it in). These are triggering conditions, so any one of them
    # admits the unit: niri and Plasma both push their session environment
    # into the user manager, while the gamescope seat imports nothing. A
    # skipped condition is not a failure, so nothing retries.
    systemd.user.services.kdeconnect.Unit.ConditionEnvironment = [
      "|WAYLAND_DISPLAY"
      "|DISPLAY"
      "|XDG_CURRENT_DESKTOP"
    ];

    # Discovery and pairing need TCP+UDP 1714-1764 reachable, which a
    # standalone home configuration cannot arrange: the matching system
    # module (cyberfighter.features.kdeconnect) opens them on the host.
  };
}
