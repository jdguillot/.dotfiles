{
  config,
  lib,
  ...
}:

let
  cfg = config.cyberfighter.features.ssh;
  systemUser = config.cyberfighter.system.username;
  standardAuthorizedKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBUyIMVw6JsHKA53g8WmxN5gkA0Qy/Gh1lmv8IqiXD5L cyberfighter@razer-nixos"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJq8jkRxEPluMdKOpipdV3Q3Xk7nVWCat22/viMon2C1"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL283JLrCc6GKpFQibuhGHTjvKJxfNQt4dCiJ4cRydII jdguillot@work-nix-wsl"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINzDIEawDjVkkleRbQlliqcGSAl/yW0FcAm11ScpHk9l deptui-agent@ryzn-server"
  ];
  rootAuthorizedKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBUyIMVw6JsHKA53g8WmxN5gkA0Qy/Gh1lmv8IqiXD5L cyberfighter@razer-nixos"
  ];
in
{
  options.cyberfighter.features.ssh = {
    enable = lib.mkEnableOption "OpenSSH server";
  };

  config = lib.mkIf cfg.enable {
    users.users.root.openssh.authorizedKeys.keys = rootAuthorizedKeys;
    users.users.${systemUser}.openssh.authorizedKeys.keys = standardAuthorizedKeys;

    services.openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = lib.mkDefault true;
        AllowUsers = null;
        UseDns = true;
        X11Forwarding = false;
        PermitRootLogin = lib.mkDefault "prohibit-password";
      };
    };
  };
}
