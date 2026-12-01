{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.gaming;
in
{
  options.cyberfighter.features.gaming = {
    enable = lib.mkEnableOption "Gaming support with Steam and related tools";
  };

  config = lib.mkIf cfg.enable {
    programs.steam = {
      enable = true;
      package = pkgs.steam.override {
        # -pipewire: on Wayland, Steam's desktop capture (SteamVR desktop
        # view, Remote Play) yields empty green frames without it.
        extraArgs = "-system-composer -pipewire";
      };
      remotePlay.openFirewall = true;
      localNetworkGameTransfers.openFirewall = true;
      gamescopeSession.enable = true;
    };

    programs.gamemode.enable = true;

    environment.systemPackages = with pkgs; [
      mangohud
      ludusavi
      protonup-ng
    ];

    environment.sessionVariables = {
      STEAM_EXTRA_COMPAT_TOOLS_PATHS = "\${HOME}/.steam/root/compatibilitytools.d";
    };
  };
}
