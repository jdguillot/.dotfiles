# gaze -- face authentication (github:GunduLabs/gaze). Thin
# `cyberfighter.features.gaze` wrapper around the upstream module
# (`inputs.gaze.nixosModules.gaze`): the gazed daemon, CLI, PAM modules,
# and per-service `security.pam.services.<name>.gaze.*` options all come
# from upstream, which face-auths `sudo` and `polkit-1` by default with
# the password kept as fallback. Further tuning (hybrid policy, liveness
# level, ...) goes through `services.gaze.settings` directly.
{
  config,
  lib,
  inputs,
  ...
}:

let
  cfg = config.cyberfighter.features.gaze;
in
{
  imports = [ inputs.gaze.nixosModules.default ];

  options.cyberfighter.features.gaze = {
    enable = lib.mkEnableOption "Gaze face authentication";

    rgbCamera = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/dev/video0";
      description = ''
        RGB camera node. The upstream default `"primary"` goes through
        PipeWire, which needs a user session to lend the root daemon a
        stream fd -- flaky for enrollment handoff and absent entirely at
        greeters/lock screens. A direct `/dev/video*` node avoids that.
        NOTE: with the upstream default `mutableConfig = true`, the config
        file is seeded once; changing this later needs a matching edit to
        /etc/gaze/config.toml (or set `services.gaze.mutableConfig = false`).
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.gaze = {
      enable = true;
      settings.cameras = lib.optionalAttrs (cfg.rgbCamera != null) {
        rgb = cfg.rgbCamera;
      };
    };

    # The DMS lock screen authenticates against this service when it exists
    # (falling back to `login`), so face auth is scoped to the lock screen.
    security.pam.services.dankshell.gaze.enable = true;
  };
}
