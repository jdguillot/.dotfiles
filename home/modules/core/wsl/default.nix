# WSL: Windows path integration with an auto-detected, cached username
# (~140ms once, ~0.5ms after; cache in ~/.cache/wsl-paths, nothing in git).
# Shell functions: home/modules/features/shell/shell-functions.{sh,fish}.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.wsl;
  isWsl = config.cyberfighter.profile.enable == "wsl";
  # Bridge the Windows 1Password named pipe to ~/.1password/agent.sock via
  # npiperelay.exe (Windows) + socat (Linux). Starts once per shell session.
  npiperelayBridge = ''
    export SSH_AUTH_SOCK="$HOME/.1password/agent.sock"
    # Probe agent — restart bridge if unreachable or pipe is stale.
    # Exit 2 = socket missing; "communication with agent failed" = socat alive but pipe dead.
    _agent_out=$(timeout 2 ssh-add -l 2>&1)
    _agent_rc=$?
    if [ "$_agent_rc" -eq 2 ] || echo "$_agent_out" | grep -qi "communication with agent failed"; then
      pkill -f "socat.*agent\\.sock" 2>/dev/null
      rm -f "$SSH_AUTH_SOCK"
      (setsid nohup socat \
        UNIX-LISTEN:"$SSH_AUTH_SOCK",fork \
        EXEC:"npiperelay.exe -ei -s //./pipe/openssh-ssh-agent",nofork \
        </dev/null >/dev/null 2>&1 &)
    fi
  '';
in
{
  options.cyberfighter.wsl = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = isWsl;
      description = "Enable WSL-specific configurations";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        cyberfighter.features.sops.enable = lib.mkDefault true;

        home = {
          # WSL utilities (wslpath, wslvar, etc) are provided by WSL itself

          # Set WSL-specific environment variables
          sessionVariables = {
            # Use Windows Chrome as default browser in WSL
            BROWSER = "/mnt/c/Program Files/Google/Chrome/Application/chrome.exe --new-tab";
          };

          # Windows system paths.
          sessionPath = [
            "/mnt/c/Windows/System32"
            "/mnt/c/Windows/System32/OpenSSH"
            "/mnt/c/Windows/System32/WindowsPowerShell/v1.0"
            "/mnt/c/Program Files/Docker/Docker/resources/bin"
          ];
        };

        # WSL-specific shell initialization
        programs = {
          # Windows user paths: a shell function auto-detects the Windows
          # home and caches it (see the file header).
          bash.initExtra = lib.mkIf isWsl "setup-wsl-windows-paths";

          zsh.initContent = lib.mkIf isWsl (
            ''
              # Deduplicate PATH entries to reduce overhead
              typeset -U path
            ''
            + "setup-wsl-windows-paths"
          );

          fish.interactiveShellInit = lib.mkIf isWsl (
            ''
              # Source fish functions for WSL helpers
              source ${../../features/shell/shell-functions.fish}
            ''
            + "setup-wsl-windows-paths"
          );
        };
      }

      (lib.mkIf (config.cyberfighter.features.ssh.enable && config.cyberfighter.features.ssh.onepass) {
        home.packages = [ pkgs.socat ];

        home.activation.ensureNpiperelay = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          _win_profile=$(/mnt/c/Windows/System32/cmd.exe /c "echo %USERPROFILE%" 2>/dev/null | tr -d '\r\n')
          if [ -n "$_win_profile" ]; then
            _win_home=$(/sbin/wslpath "$_win_profile")
            _winget="$_win_home/AppData/Local/Microsoft/WindowsApps/winget.exe"
            _links="$_win_home/AppData/Local/Microsoft/WinGet/Links"
            _npiperelay="$_links/npiperelay.exe"
            if [ ! -f "$_npiperelay" ]; then
              # Check if it's already installed in WinGet Packages (but not linked yet)
              _pkg_exe=$(find "$_win_home/AppData/Local/Microsoft/WinGet/Packages" \
                -name "npiperelay.exe" 2>/dev/null | head -1)
              if [ -n "$_pkg_exe" ]; then
                echo "npiperelay.exe found in packages, linking to WinGet Links..."
                $DRY_RUN_CMD cp "$_pkg_exe" "$_npiperelay"
              elif [ -x "$_winget" ]; then
                echo "npiperelay.exe not found — installing via winget..."
                "$_winget" install --id jstarks.npiperelay \
                  --accept-package-agreements --accept-source-agreements --silent || true
                # After install, link from packages to links
                _pkg_exe=$(find "$_win_home/AppData/Local/Microsoft/WinGet/Packages" \
                  -name "npiperelay.exe" 2>/dev/null | head -1)
                [ -n "$_pkg_exe" ] && $DRY_RUN_CMD cp "$_pkg_exe" "$_npiperelay"
              else
                echo "warning: npiperelay.exe not found and winget.exe not available" >&2
              fi
            fi
          fi
        '';
        programs = {

          bash.initExtra = npiperelayBridge;
          zsh.initContent = lib.mkAfter npiperelayBridge;
          fish.interactiveShellInit = lib.mkAfter ''
            set -x SSH_AUTH_SOCK "$HOME/.1password/agent.sock"
            # Probe agent — restart bridge if unreachable or pipe is stale
            set _agent_out (timeout 2 ssh-add -l 2>&1)
            set _agent_rc $status
            if test $_agent_rc -eq 2; or echo "$_agent_out" | grep -qi "communication with agent failed"
              pkill -f "socat.*agent\\.sock" 2>/dev/null
              rm -f "$SSH_AUTH_SOCK"
              setsid nohup socat \
                UNIX-LISTEN:"$SSH_AUTH_SOCK",fork \
                EXEC:"npiperelay.exe -ei -s //./pipe/openssh-ssh-agent",nofork \
                </dev/null >/dev/null 2>&1 &
            end
          '';
        };
      })
    ]
  );
}
