{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.tools.jujutsu;
  sopsSecrets = config.sops.secrets or { };
  nameSecretPath = sopsSecrets."personal-info/fullname".path or null;
  emailSecretPath = sopsSecrets."personal-info/email".path or null;
  useSecretsForIdentity =
    cfg.useSecretsForIdentity && nameSecretPath != null && emailSecretPath != null;
in
{
  options.cyberfighter.features.tools.jujutsu = {
    enable = lib.mkEnableOption "Jujutsu VCS";

    useSecretsForIdentity = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Read user.name and user.email from sops personal-info secrets at activation";
    };

  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        programs.jujutsu.enable = true;
      }

      # When using sops secrets, write jj identity via activation script
      (lib.mkIf useSecretsForIdentity {
        home.activation.jjIdentityFromSops = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] (
          let
            systemctl = config.systemd.user.systemctlPath;
          in
          ''
            systemdStatus=$(${systemctl} --user is-system-running 2>&1 || true)
            if [[ $systemdStatus == 'running' || $systemdStatus == 'degraded' ]]; then
              ${systemctl} --user start --wait sops-nix || true
            fi
            if [ -f "${nameSecretPath}" ] && [ -f "${emailSecretPath}" ]; then
              _jj_name=$(cat "${nameSecretPath}")
              _jj_email=$(cat "${emailSecretPath}")
              _jj_config="${config.home.homeDirectory}/.config/jj/config.toml"
              if [ -f "$_jj_config" ]; then
                $DRY_RUN_CMD ${lib.getExe pkgs.gnused} -i \
                  -e "s|^name = .*|name = \"$_jj_name\"|" \
                  -e "s|^email = .*|email = \"$_jj_email\"|" \
                  "$_jj_config"
              fi
            fi
          ''
        );
      })
    ]
  );
}
