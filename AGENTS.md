# Agent instructions — NixOS dotfiles

Modular NixOS + Home Manager flake. Hosts declare intent through the
shared `cyberfighter.*` option namespace and the modules translate that
into upstream NixOS/Home Manager settings.

**This is a public repo.** See "Security and privacy" below before
committing anything.

This file is the single source of truth for agent instructions;
`CLAUDE.md`, `GEMINI.md`, and `.github/copilot-instructions.md` are
pointers back here. Detailed references live in `docs/` — consult them
instead of guessing, and keep them current (see "Documentation"):

- `docs/HOSTS.md` — flake outputs, host folders, templates
- `docs/MODULES.md` — NixOS module reference for `modules/`
- `docs/HOME-MANAGER.md` — Home Manager modules in `home/modules/`
- `docs/DEPLOYMENT.md` — local rebuilds, `deploy-rs`, `nixos-anywhere`
- `docs/SOPS.md` — secrets workflows
- `docs/CI.md` — the self-hosted Actions workflows and the weekly bump
- `docs/RECOMMENDATIONS.md` — repo conventions and their rationale
- `docs/WORKAROUNDS.md` — the register of temporary fixes waiting on
  upstream, and how the weekly bump retires them

## Build, test, deploy

- **New files must be tracked in git before any build or switch** —
  flakes only see tracked files, and the failure mode (file silently
  missing from the eval) is confusing. `git add` first, always.
- Local system switch: `sudo nixos-rebuild switch --flake .#<hostname>`
- Test without creating a boot entry:
  `sudo nixos-rebuild test --flake .#<hostname>`
- Home Manager only: `home-manager switch --flake .#<user>@<hostname>`
- Interactive-shell aliases exist for the human workflow: `ns`
  (system + home), `hs` (home only), `nb` (boot + home), `nu` (flake
  update), `np` (tack update). Agents should use the full commands
  above.
- Build one host without activating (good pre-flight check):
  `nix build .#nixosConfigurations.<hostname>.config.system.build.toplevel`
- Hostnames and users are centralized in `hosts/default.nix`; the flake
  outputs list every valid `<hostname>` and `<user>@<hostname>` target.
- Two lockfiles: `flake.lock` pins flake inputs (nixpkgs, home-manager,
  …); `.tack/pins.toml` declares vendored third-party sources (skill
  repos, DMS plugins, pinned app trees), locked in `.tack/pins.lock.json`
  — update with `tack update <name|group>`, never by hand-editing the
  lock. New pins: `tack add <name> github:<owner>/<repo>/<branch>`, or
  two lines (`[inputs.<group>.<name>]` + `url`) in `pins.toml` followed
  by `tack update <name>`. Nix reads them as `(import ./.tack).<name>`
  (a store path; tag/version under `._meta.<name>`). tack calls the
  GitHub API per pin, so set `GH_TOKEN` or `TACK_NIX_CONF_TOKENS=1`. See
  `docs/RECOMMENDATIONS.md`.

### Build on hosts with horsepower

Check which machine you are on before building (`hostname`, and `nproc`
/ `free -h` if unsure). Laptops and WSL instances should not chew
through another host's desktop-sized closure. Two better options:

- Build/switch on the machine that owns the config when you are on it.
- Use `deploy-rs` for remote targets, with `--remote-build` when the
  destination is the beefier machine — the closure is then built on the
  target instead of being built locally and copied over:
  `deploy .#<hostname> --remote-build` (or `.#<hostname>.system` /
  `.#<hostname>.home` for a single profile). Nodes are declared in
  `deploy.nodes` in `flake.nix`; see `docs/DEPLOYMENT.md`.

### Scope your checks — don't `nix flake check` the whole repo

`nix flake check` evaluates deploy checks for every host, including ones
with much larger package sets, which wastes a lot of time for a
one-host change. Instead, build or eval only the host(s) you touched:

```bash
nix eval .#nixosConfigurations.<hostname>.config.system.build.toplevel.drvPath
```

Format with `nix fmt` before committing; CI builds
`.#checks.x86_64-linux.formatting`, which fails on any file `nix fmt`
would change. In Claude Code, a PostToolUse hook in
`.claude/settings.json` runs `nix fmt` on each `.nix` file as it is
edited.

Run the full check only when a change is genuinely cross-host (e.g.
`flake.nix`, `modules/core/`, or `hosts/default.nix`).

## Pattern: adding a new host

The attribute name in `hosts/default.nix`, the `system.hostname` value,
and the folder name under `hosts/` must all be the same string — the
flake and `.nixd-hosts.json` rely on that.

1. Add a metadata entry to `hosts/default.nix` (profile, hostname,
   username, stateVersion — never change stateVersion on an existing
   host — plus `home`: the folder under `home/` or `null`, and
   `deploy`: `null`, `"system"`, or `"system+home"`). `flake.nix` and
   the CI build matrix derive everything from this entry; there is no
   separate flake or workflow registration.
2. Create `hosts/<hostname>/configuration.nix`, starting from a
   template in `hosts/templates/`. Add `hardware-configuration.nix` and
   (for disko/nixos-anywhere installs) `disk-config.nix` as needed.
   Host-local service config files (compose files, native configs) live
   in this folder too.
3. For a brand-new machine, provision with `nixos-anywhere`
   (`scripts/nixos-anywhere.sh`, `docs/DEPLOYMENT.md`).
4. Update the host table in `README.md` and `docs/HOSTS.md`.

What a host is *for* is declared as `traits = [ "dev" ]` on its
`hosts/default.nix` entry; `modules/core/traits` exposes each as
`cyberfighter.traits.<name>` to both system and home modules, whose
dev-flavored defaults key off it. Don't add per-host/per-user enable
lines for things a trait already covers.

Host configs set `cyberfighter.*` options in one properly **nested**
attrset — do not flatten into repeated dotted paths:

```nix
{
  cyberfighter = {
    system.extraGroups = [ "docker" ];
    features = {
      docker.enable = true;
      tailscale.enable = true;
    };
  };
}
```

Profile and system identity (hostname, username, stateVersion) default
from the host's entry in `hosts/default.nix` — hosts set only what
deviates.

## Pattern: adding a new module

1. Create `modules/features/<name>/default.nix` (or a subfolder of an
   existing family like `modules/features/ai/`). Define options under
   `cyberfighter.features.<name>` using `lib.mkEnableOption` /
   `lib.mkOption`, and gate all config behind `lib.mkIf cfg.enable`.
2. Register the import in `modules/default.nix`.
3. Ship the service's config files in native format next to the module
   (see "Native config files" below); `modules/features/traefik/` is
   the reference example. A service that runs as a container pins its
   image by tag in the compose file; the weekly bump finds every `image:`
   line there and moves it within its major, and a `# bump:` comment on
   the line above declares the exceptions (`docs/CI.md`, "Container
   images"). A project with a database sets `snapshot.dir` on its compose
   project and declares the directory with a `v` tmpfiles rule.
4. Home Manager modules follow the same shape under
   `home/modules/{core,features}/`, registered in
   `home/modules/default.nix`.
5. Add the module to `docs/MODULES.md` (or `docs/HOME-MANAGER.md`) and
   the README overview.

Core modules (`modules/core/`) are for things every host needs
(profiles, system identity, users, nix settings); features are opt-in.

Where a change belongs:

- A feature's behavior — its scripts, timers, secrets staging, routes —
  lives in its module, even when only one host uses it. Hosts select
  modules and supply machine-specific values.
- The host where a problem was found does not decide where its fix
  belongs.
- Use upstream options first. Add a `cyberfighter.*` option for an
  actual choice a host makes, not for hypothetical reuse.
- A module that needs something another module owns (a route, a docker
  network, a compose project) adds an entry to that module's option
  instead of configuring the resource itself.

## Pattern: recording a temporary workaround

A fix that only exists because upstream is broken — an override, a patch,
a mount, a version pinned in code, a setting on a machine outside this
repo — gets an entry in `workarounds.nix` with a `resolved` probe naming
the upstream event that ends it, and every block of code it adds is fenced
by `# WORKAROUND(<id>)` / `# END WORKAROUND(<id>)`. The weekly bump probes
each entry and retires `auto` entries by deleting those blocks; `manual`
entries are reported until a person removes them. See
`docs/WORKAROUNDS.md`. A single nixpkgs package that stops building or
ships broken gets a `pin` entry there (`.github/scripts/pin-package.sh`),
which keeps it at the revision the hosts already run while the rest of
nixpkgs moves — never a hold on all of nixpkgs. Held *inputs* are a
different mechanism (the hold ledger in `docs/CI.md`) for breakage wider
than one package; the register is for code.

## Configuration style

### Native config files over Nix-rendered options

Keep whole config files in their upstream format (`compose.yaml`,
`traefik.toml`, `litellm-config.yaml`, …) and wire them in from Nix.
Why: they map 1:1 to upstream docs, and the editor/LSP tooling for that
file type keeps working. Fill per-host values with
`pkgs.replaceVars ./file.toml { NAME = cfg.value; }` and `@NAME@`
placeholders — the build fails on a leftover or unused placeholder,
which catches drift. If only a couple of settings are needed, setting
them directly through Nix options is fine; whole config files should be
native.

### Services via docker compose, software via Nix

Prefer running services as docker compose projects (native
`compose.yaml` included through Nix, brought up by a systemd oneshot —
see the traefik module) rather than porting everything to
`services.*` NixOS options. Why: compose files track the service's own
docs and are portable. Installed software, on the other hand, should
come from Nix packages, not ad-hoc installs.

### Nix code style

- 2-space indentation, no tabs; Unix LF line endings only.
- Function parameters on separate lines; imports at the top.
- Use `lib.mkDefault` in profiles/modules so hosts can override; use
  `lib.mkEnableOption` for feature switches.
- Comments: 1–3 lines, facts and non-obvious constraints only — the
  "why" the code can't say itself. No history, no narrative, no
  restating the next line.

## Git workflow

- Commit as you go — small commits while iterating keep rollback points
  during rebuild/switch testing.
- Before pushing upstream, squash/rewrite the WIP commits into logical
  chunks of work. Ask before pushing.
- Commit messages follow conventional style seen in history:
  `feat(hosts): …`, `fix(secrets): …`, `docs(…): …`.
- Never include agent-session links or IDs in commit messages (e.g.
  `Claude-Session:` trailers pointing at a claude.ai session). A
  `Co-Authored-By` line is fine; session references are not.

## Security and privacy (public repo)

- No plaintext secrets, tokens, private hostnames, internal IPs, or
  emails in the repo. Secrets go through sops-nix (`secrets/`,
  `docs/SOPS.md`); private values reach configs via sops templates /
  dotenv interpolation at activation time, never at eval time.
- Before every commit, do a quick security pass over the diff: staged
  secrets, keys, internal URLs/hostnames, anything identifying.
- No upstream issue/PR references in commit messages: a URL or
  `owner/repo#N` posts a "referenced" event on the other project's
  tracker when pushed. Write them out (`owner/repo issue N`); the tracked
  `.githooks/commit-msg` hook rewrites any that slip through via
  `.github/scripts/sanitize-refs.sh --commit`. It is active when
  `core.hooksPath` is `.githooks` (set by the Home Manager git module) —
  don't commit with `--no-verify`. URLs in files are fine.

## Documentation

When a change alters behavior, layout, hosts, or modules, update the
docs in the same change: the README (host table, overview) plus the
relevant `docs/*.md`. This file went stale once precisely because docs
weren't updated alongside the code — don't repeat that. Don't duplicate
volatile facts (host lists, module lists) into new places; link to the
single source instead.

## Working style

- **Teach while you work.** When summarizing changes for the user,
  explain *why* something was done a particular way, not just what
  changed — treat nontrivial decisions as teaching moments.
- **Fetch current docs before changing a service's settings.** Pull the
  service's latest upstream documentation (context7, web) before
  editing its config — defaults and recommendations move faster than
  training data.
- **Search GitHub issues when troubleshooting.** Before deep debugging,
  check the relevant project's issues (nixpkgs, NixOS-WSL, home-manager,
  the service itself) for the same symptom and any known fix or
  workaround.
