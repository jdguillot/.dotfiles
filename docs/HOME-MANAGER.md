# Home Manager modules

This repo's Home Manager layer lives in `home/modules/` and mirrors the system-side `cyberfighter.*` namespace so host and user configuration stay consistent.

## Layout

```text
home/modules/
├── core/
│   ├── common/
│   ├── packages/
│   ├── profiles/
│   ├── system/
│   ├── users/
│   └── wsl/
└── features/
    ├── desktop/
    ├── editor/
    ├── git/
    ├── kdeconnect/
    ├── noctalia/
    ├── shell/
    ├── sops/
    ├── ssh/
    ├── terminal/
    ├── themes/
    └── tools/
```

## Core namespaces

### `cyberfighter.profile`

- `cyberfighter.profile.enable` with `desktop`, `minimal`, or `wsl`

Defaults from the host's `profile` in `hosts/default.nix` (via the `hostMeta` specialArg, same pattern as traits); set it only to break the host/home symmetry.

### `cyberfighter.system`

Key options:

- `cyberfighter.system.username`
- `cyberfighter.system.homeDirectory`
- `cyberfighter.system.stateVersion`

### `cyberfighter.common`

Key option:

- `cyberfighter.common.enable`

This is the baseline user environment layer for shared settings and small conveniences.

### `cyberfighter.packages`

Key options:

- `cyberfighter.packages.includeDev`
- `cyberfighter.packages.extraPackages`

### `cyberfighter.users`

Key option:

- `cyberfighter.users.extraGroups`

This is metadata only on the Home Manager side; it does not replace system-side user/group declarations.

### `cyberfighter.wsl`

Key options:

- `cyberfighter.wsl.enable`
- `cyberfighter.wsl.includeWindowsPaths`
- `cyberfighter.wsl.windowsUsername`
- `cyberfighter.wsl.extraWindowsPaths`
- `cyberfighter.wsl.includeSystemPaths`

Notes:

- If `windowsUsername` is set, the module uses a fast path for Windows-path setup.
- If `includeWindowsPaths = true`, the module falls back to slower `wslpath`/`wslvar` discovery.
- When `features.ssh.enable = true` and `features.ssh.onepass = true`, the module also bridges the Windows 1Password SSH agent into WSL using `npiperelay.exe` and `socat`.

## Main feature modules

| Module | Main options | Notes |
| --- | --- | --- |
| `git` | `enable`, `extraSettings` | configures Git, Delta, and repo-specific include patterns; personal commits are SSH-signed with the 1Password item titled after the host (any vault), which it also adds to the 1Password SSH agent's `agent.toml` alongside the Private vault |
| `shell` | `enable`, `bash.enable`, `fish.enable`, `fish.plugins`, `extraSessionVariables`, `extraAliases` | shared shell entry point |
| `terminal` | `enable` | shared terminal entry point |
| `editor` | `enable`, `vim.enable`, `vim.plugins`, `neovim.enable`, `vscode.enable`, `vscode.extensions` | shared editor entry point |
| `desktop` | `enable`, `firefox.enable`, `firefox.package`, `bitwarden.enable`, `extraPackages` | desktop applications for user environments |
| `ssh` | `enable`, `onepass`, `extraConfig`, `hosts` | SSH client config plus optional encrypted host snippets |
| `sops` | `enable` | enables the Home Manager `sops-nix` wrapper |
| `tools` | `enable`, `enableDefault`, `extraPackages` | shared CLI/tool bundle |
| `noctalia` | `enable` | Noctalia v5, the fallback shell beside DMS: Home Manager's `programs.noctalia` with nixpkgs' package and a native `config.toml` (validated at build time); GUI changes go to `~/.local/state/noctalia/settings.toml` and override it |
| `dank` | `enable`, `apps.{monitor,search,calendar}`, `extraQtPackages`, `capture.{enable,repo,target,watch}`, `plugins.{enable,exclude,extra}` | DankMaterialShell plus dgop/dsearch/dcal; `extraQtPackages` puts QML modules that DMS plugins need on the shell's import path; `capture` mirrors DMS's settings.json back into the checkout when the GUI saves; `plugins` deploys the npins-pinned plugin set — see [DESKTOP-STYLES.md](DESKTOP-STYLES.md) |
| `hermes` | `enable`, `configFile`, `environmentFiles`, `extraPackages` | the Hermes CLI and its gateway as a systemd user service, through upstream's `homeManagerModules.default` (`HERMES_HOME=~/.hermes`). Credentials stay a system sops secret owned by the user -- the user's age key is not a recipient of `secrets/secrets.yaml` -- passed in `environmentFiles`; the host enables linger. A changed dotenv reaches the gateway on its next start (`systemctl --user restart hermes-agent`) |
| `kdeconnect` | `enable`, `package`, `indicator` | runs `kdeconnectd` in the graphical session for phone pairing. The host must also set `cyberfighter.features.kdeconnect.enable` — a standalone home configuration cannot open 1714-1764 itself |
| `niri` | `enable`, `style`, `shells`, `shell` | niri config deploy; `style` sets the visual variant, `shells` installs the desktop shell layers (`noctalia`, `dank`), `shell` seeds which one a fresh home starts on. Switch at login via the `Niri (…)` greeter sessions or in place with `niri-shell <name>` — see [DESKTOP-STYLES.md](DESKTOP-STYLES.md) |

## Shell submodules

| Submodule | Main options | Notes |
| --- | --- | --- |
| `shell.zsh` | `enable`, `enableCompletion`, `lazyLoadCompletion`, `enableAutosuggestions`, `enableSyntaxHighlighting`, `historySize`, `enableOhMyZsh`, `ohMyZshPlugins`, `enableStartupJoke`, `extraInitContent` | primary interactive-shell module in this repo |
| `shell.fish` | `enable` | enables Fish-specific config and hooks |
| `shell.starship` | `enable`, `useDefaultConfig`, `extraSettings` | Starship prompt setup |

Notes:

- The shell module defines shared aliases such as `ns`, `hs`, `nu`, `np` and
  `nb`. They all call the `cf-nix` wrapper
  (`home/modules/features/shell/cf-nix.sh`), which prints a banner ahead of
  each stage — two for `ns`/`nb`, one for the system rebuild and one for the
  Home Manager switch. Extra args pass through to the underlying commands,
  and `$CF_DOTFILES` overrides the flake path (default `~/.dotfiles`).
- WSL-specific shell path setup is layered in through `cyberfighter.wsl.*`, not through the shell module directly.

## Terminal submodules

| Submodule | Main options | Notes |
| --- | --- | --- |
| `terminal.alacritty` | `enable`, `launchTmux`, `settings` | shared Alacritty defaults (theme, font, tmux launch); `settings` merges over them with the full upstream surface, no renamed options |
| `terminal.ghostty` | `enable`, `launchTmux`, `settings` | shared Ghostty defaults; `settings` merges over them with the full upstream surface, no renamed options |

## Editor submodules

| Submodule | Main options | Notes |
| --- | --- | --- |
| `editor.lazyvim` | `enable`, `dev`, `extraPackages`, `languageServers`, `formatters`, `treesitterParsers` | packaged LazyVim stack; `dev` (default: the host's dev trait) gates LSPs, language extras, DAP, copilot, formatters, and the notes stack — off it, LazyVim is a pure editor |
| `editor.zed` | `enable` | Zed editor module |
| `editor.micro` | `enable` | Micro editor module |

The base `editor` module also supports simple `vim`, `neovim`, and `vscode` toggles directly under `cyberfighter.features.editor.*`.

## Themes

`cyberfighter.features.themes` is the shared palette for terminal apps. Each
theme identity is a standalone palette file under
`home/modules/features/themes/` (e.g. `catppuccin-frappe-blue.nix`); add a new
identity by dropping a file there and registering it in
`themes/default.nix`.

- `cyberfighter.features.themes.active` — the identity name (enum of the
  registered themes)
- `cyberfighter.features.themes.activeTheme` — the resolved palette

Apps read from `activeTheme` and map the tokens to their own config shape
(lazygit's `gui.theme` must be a color map, not a file path, so it cannot
point at a shared theme file).

## Tool submodules

All tool submodules live below `cyberfighter.features.tools.*`. The
agent-tooling modules (`mcp`, `skills`, `lsp`, `claude-code`,
`agentBrowser`, `opencode`, `crush`, `tmuxai`), `backblaze`, and the dev
half of the shared CLI list default to `cyberfighter.traits.dev`, so non-dev hosts get none of them
without per-user lines.

| Submodule | Main options | Notes |
| --- | --- | --- |
| `tmux` | `enable`, `shell`, `historyLimit`, `escapeTime`, `theme` | tmux config |
| `zellij` | `enable` | Zellij multiplexer |
| `yazi` | `enable`, `theme` | terminal file manager |
| `btop` | `enable`, `theme` | system monitor |
| `lazygit` | `enable`, `settings` | Git TUI; `gui.theme` defaults from `cyberfighter.features.themes.activeTheme` |
| `jujutsu` | `enable`, `userName`, `userEmail`, `useSecretsForIdentity`, `extraSettings` | can consume SOPS identity data |
| `carapace` | `enable`, `enableZshIntegration`, `enableBashIntegration`, `enableFishIntegration` | shell completion helpers |
| `direnv` | `enable` | direnv integration |
| `cargoSweep` | `enable`, `paths`, `days`, `frequency` | weekly systemd user timer running `cargo sweep --recursive --time` over `~/projects`; uses `--time` because `--installed` asks rustup, which has no Nix toolchains |
| `rofi` | `enable` | app launcher |
| `sesh` | `enable` | session helper |
| `fastfetch` | `enable` | system info output |
| `opencode` | `enable`, `theme` | opencode config |
| `crush` | `enable`, `remoteProvider.enable` | Crush (Charm's terminal agent); providers mirror opencode's (`ollama` + `ryzn-remote` incl. CF Access headers), fed from sops via `$(cat …)` substitutions crush expands at startup; installs the binary itself (not in devPackages) |
| `tmuxai` | `enable`, `remoteProvider.enable`, `models.coder`, `models.small`, `contextSize` | TmuxAI in-tmux assistant (no upstream HM module — native `config.yaml`); direct-Ollama provider only since tmuxai has no custom-header support for the CF tunnel; the sops URL is exported by a wrapper around the binary |
| `mc` | `enable` | Midnight Commander wrapper; note the option name is `mc`, not `midnight-commander` |
 | `lsp` | `enable` | one server table feeding LSP diagnostics to both Claude Code (generated plugin) and opencode (settings.lsp, auto-download disabled); commands resolve from PATH — the config-language servers (incl. rust-analyzer, typescript-language-server) from devPackages |
| `agentBrowser` | `enable`, `browserPackage` | agent-browser CLI (ref-based browser automation for AI agents); wrapped to drive nixpkgs chromium since the upstream Chrome download cannot run on NixOS |
| `backblaze` | `enable`, `region`, `credentials.enable`, `credentials.keyIdSecret`, `credentials.keySecret` | Backblaze B2: the CLI as `b2` (nixpkgs names it `backblaze-b2`), the `stu` S3 TUI, and Backblaze's `b2-mcp` server built from an npins pin (frozen: a bump also needs its `pnpmDeps` hash refreshed). With `credentials.enable` one sops-held application key (`backblaze/key-id`, `backblaze/application-key` in `secrets/secrets.yaml`, so only on homes whose user age key is a recipient of that file) authorizes `b2`, the `stu-b2` wrapper (needs `region`; its own S3 credentials file, `~/.aws` untouched) and the opt-in `mcp.use.backblaze` entry. The MCP server registers tools from the key's capabilities, so scope the key |
| `mcp` | `enable`, `use`, `githubTokenSecret`, `truenas.{urlSecret,userSecret,keySecret,tlsCaSecret}`, `context7ApiKey` | single source of truth for MCP servers, merged into Claude Code, opencode, Copilot, and Crush configs plus tmuxai's `mcp.json`; Claude Code and tmuxai get servers with file-ref env values (sops secrets) wrapped in a launcher that reads the files, since both pass `{file:…}` through literally; the catalog lives in the module and `use.<name>` toggles entries per home (unknown names fail an assertion); only broadly useful servers default on — domain-specific ones are scoped per-project (see `docs/RECOMMENDATIONS.md`); `use.truenas` runs TrueNAS's `truenas-mcp` (npins pin, frozen with its `vendorHash`) with `--read-only`, host, key owner and key from `truenas/*` in `secrets/secrets.yaml` — give the key's user the Read-Only Administrator role so TrueNAS refuses writes too |
| `claude-code` | `enable`, `remoteControl`, `feedback`, `extraSettings` | Claude Code settings that should hold on every install &mdash; Remote Control and feedback are off unless a home turns them on. Merged into the **mutable** `~/.claude/settings.json` at activation (declared keys win, hand-set ones survive) rather than through `programs.claude-code.settings`, which writes that file as a read-only store symlink and would leave `/config` nowhere to save the model, theme or effort level. Skills and LSP servers come from `skills` and `lsp`; this module only owns `settings.json` |
| `skills` | `enable`, `extraSkills` | shared agent skills for Claude Code, opencode, Crush, and TmuxAI; the vendored catalog is a data table in the module (one line per skill, `requires` pairs companions), third-party skill repos are pinned via npins (see `docs/RECOMMENDATIONS.md`), local skills live in the module's `skills/` folder |

## SSH and SOPS integration

### `cyberfighter.features.ssh`

The SSH module does three things:

- manages the base Home Manager SSH client config
- optionally points `SSH_AUTH_SOCK` at `~/.1password/agent.sock`
- optionally renders host aliases from encrypted SOPS data in `home/modules/features/ssh/ssh-hosts.yaml`

Example:

```nix
{
  cyberfighter.features.ssh = {
    enable = true;
    onepass = true;
    hosts = [
      "thkpd-pve1"
      "simple-vm"
    ];
  };
}
```

If `hosts` is non-empty and `ssh-hosts.yaml` exists, the module enables the Home Manager SOPS layer by default and generates an `Include` file for those host aliases.

### `cyberfighter.features.sops`

The Home Manager SOPS wrapper is intentionally small.

When enabled, it:

- uses `secrets/secrets_common.yaml`
- stores an age key at `~/.config/sops/age/keys.txt`
- exposes these shared secrets:
  - `personal-info/fullname`
  - `personal-info/email`
  - `personal-info/github`
  - `personal-info/work-email`
  - `personal-info/work-github`

See [`SOPS.md`](SOPS.md) for the full secrets workflow.

## Practical examples

### Desktop-oriented home config

```nix
{
  cyberfighter = {
    # profile and system identity default from hosts/default.nix
    packages.includeDev = true;

    features = {
      ssh = {
        enable = true;
        onepass = true;
        hosts = [ "simple-vm" ];
      };

      shell = {
        fish.enable = true;
        zsh.enable = true;
        starship.enable = true;
      };

      editor = {
        neovim.enable = true;
        lazyvim.enable = true;
      };

      terminal = {
        enable = true;
        ghostty.enable = true;
      };

      desktop = {
        enable = true;
        firefox.enable = true;
        bitwarden.enable = true;
      };

      tools = {
        tmux.enable = true;
        lazygit.enable = true;
        yazi.enable = true;
        copilotMcp.enable = true;
      };
    };
  };
}
```

### WSL-focused home config

```nix
{
  cyberfighter = {
    profile.enable = "wsl";

    wsl = {
      enable = true;
      windowsUsername = "mywindowsuser";
      includeSystemPaths = false;
    };

    features = {
      ssh = {
        enable = true;
        onepass = true;
      };

      shell.zsh.enable = true;
      editor.lazyvim.enable = true;
      tools.direnv.enable = true;
    };
  };
}
```

## Current usage patterns in this repo

The checked-in home configs currently show three broad patterns:

- `home/cyberfighter/home.nix`: full desktop-oriented setup with SSH, Fish/Zsh, LazyVim, Zed, Ghostty, Alacritty, Bitwarden, Noctalia, and several tool submodules
- `home/jdguillot/home.nix`: work-oriented WSL setup with SSH, LazyVim, Firefox, Direnv, cargo-sweep timer, tmux, zellij, `mc`, and work Git include files
- `home/minimal/home.nix`: smaller server/VM setup with SSH, Zsh, Neovim/LazyVim, tmux, Yazi, and a lighter tool set

## Further reading

- Home Manager manual: <https://nix-community.github.io/home-manager/>
- Home Manager options: <https://nix-community.github.io/home-manager/options.xhtml>
- `sops-nix`: <https://github.com/Mic92/sops-nix>
- MyNixOS search: <https://mynixos.com/>
