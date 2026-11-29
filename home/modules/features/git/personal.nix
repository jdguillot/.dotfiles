{
  config,
  lib,
  hostMeta,
  ...
}:
lib.mkIf (config.cyberfighter.profile.enable != "minimal") {
  cyberfighter.features.sops.enable = lib.mkDefault true;

  home.sessionVariables.OP_ACCOUNT = "my.1password.com";

  xdg.configFile."git/scripts/personal-signing-key".text = ''
    #!/run/current-system/sw/bin/bash
    printf "key::"
    # By title across all vaults: host key items are split between vaults.
    op item get "${hostMeta.system.hostname}" --fields "public key"
  '';
  xdg.configFile."git/scripts/personal-signing-key".executable = true;

  # Any agent.toml replaces 1Password's Private-vault default, so Private is
  # listed explicitly; the host's own key item may live in another vault.
  xdg.configFile."1Password/ssh/agent.toml".text = ''
    [[ssh-keys]]
    vault = "Private"

    [[ssh-keys]]
    item = "${hostMeta.system.hostname}"
  '';

  sops.templates.git-identity-personal = {
    content = ''
      [user]
      	name = ${config.sops.placeholder."personal-info/fullname"}
      	email = ${config.sops.placeholder."personal-info/email"}
      [commit]
      	gpgsign = true
      [gpg]
      	format = ssh
      [gpg "ssh"]
      	defaultKeyCommand = ${config.xdg.configHome}/git/scripts/personal-signing-key
      [tag]
      	gpgSign = true
    '';
    path = "${config.xdg.configHome}/git/identities/personal.gitconfig";
  };
}
