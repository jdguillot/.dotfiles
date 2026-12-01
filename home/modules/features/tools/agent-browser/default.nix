{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.features.tools.agentBrowser;

  # agent-browser ships no browser, and its own `agent-browser install`
  # downloads a Chrome-for-Testing binary that cannot run on NixOS. Wrap
  # the CLI to default to a nixpkgs chromium instead; --set-default keeps
  # AGENT_BROWSER_EXECUTABLE_PATH overridable from the environment.
  wrapped = pkgs.symlinkJoin {
    name = "agent-browser-wrapped";
    paths = [ pkgs.agent-browser ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/agent-browser \
        --set-default AGENT_BROWSER_EXECUTABLE_PATH ${lib.getExe pkgs.chromium}
    '';
  };
in
{
  options.cyberfighter.features.tools.agentBrowser = {
    enable = lib.mkEnableOption "agent-browser CLI for AI-agent browser automation" // {
      default = config.cyberfighter.traits.dev;
      defaultText = lib.literalExpression "config.cyberfighter.traits.dev";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ wrapped ];
  };
}
