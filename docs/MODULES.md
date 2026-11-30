# NixOS system modules

This repo's NixOS layer lives in `modules/`. Hosts mostly set `cyberfighter.*` options and let the modules translate those values into upstream NixOS settings.

## Namespace map

A small but important detail: not everything is under `cyberfighter.features.*`.

| Namespace | Purpose |
| --- | --- |
| `cyberfighter.profile.*` | system profile defaults |
| `cyberfighter.traits.*` | per-host purpose flags (`dev`), defaulted from `hosts/default.nix` |
| `cyberfighter.system.*` | host identity, locale, boot, and user metadata |
| `cyberfighter.nix.*` | Nix daemon and CLI settings |
| `cyberfighter.packages.*` | shared package bundles |
| `cyberfighter.filesystems.*` | TrueNAS/CIFS and extra file systems |
| `cyberfighter.features.*` | optional feature modules |

## Layout

```text
modules/
├── core/
│   ├── known-hosts/
│   ├── nix-settings/
│   ├── profiles/
│   ├── system/
│   ├── traits/
│   └── users/
└── features/
    ├── 1password/
    ├── ai/
    │   ├── comfyui/
    │   ├── hermes/
    │   ├── litellm/
    │   ├── odysseus/
    │   ├── ollama/
    │   └── paperclip/
    ├── attic/
    ├── auto-reboot/
    ├── bluetooth/
    ├── cachix/
    ├── cloudflared/
    ├── compose/
    ├── deptui-agent/
    ├── desktop/
    ├── docker/
    ├── filesystems/
    ├── flatpak/
    ├── fonts/
    ├── frigate/
    ├── gameserver/
    ├── gaming/
    ├── gaze/
    ├── github-runner/
    ├── graphics/
    ├── helixnotes/
    ├── immich/
    ├── kdeconnect/
    ├── networking/
    ├── packages/
    ├── pinchflat/
    ├── printing/
    ├── proxmox/
    ├── searxng/
    ├── security/
    ├── sops/
    ├── sound/
    ├── ssh/
    ├── sunshine/
    ├── syncthing/
    ├── tailscale/
    ├── traefik/
    ├── vpn/
    ├── vscode/
    └── wine/
```

## Profile defaults

`cyberfighter.profile.enable` accepts `desktop`, `wsl`, `minimal`, or `none`; it defaults from the host's `profile` in `hosts/default.nix` (via the `hostMeta` specialArg), as do `system.hostname`, `system.username`, and `system.stateVersion` — hosts only set what deviates.

| Profile | Defaults applied |
| --- | --- |
| `desktop` | enables `features.desktop`, `graphics`, `sound`; sets `networking.networkmanager = true`; enables Flatpak (the module supplies the staple package set); enables `packages.includeBase` and `packages.includeDesktop`; defaults `bootloader.type` to `systemd-boot` |
| `wsl` | keeps graphics support on, defaults `networking.networkmanager = false`, leaves desktop package bundles off, and defaults `bootloader.type` to `none` |
| `minimal` | keeps package defaults lean, defaults `networking.networkmanager = true`, keeps desktop packages off, defaults `bootloader.type` to `systemd-boot`, and disables sleep/hibernate targets |
| `none` | applies no bundled defaults |

## Core and top-level modules

### `cyberfighter.traits`

`modules/core/traits/default.nix` — one file imported by BOTH the system
and Home Manager module trees. Each trait named on a host's `traits`
list in `hosts/default.nix` becomes a `cyberfighter.traits.<name>` bool
(via the `hostMeta` specialArg) that module defaults key off; either
side can override its copy independently. Current traits: `dev` (drives
`packages.includeDev`, home agent tooling, dev CLIs, full LazyVim).
Adding a trait: add the name to `knownTraits` in the module, declare it
on hosts, gate module defaults on `config.cyberfighter.traits.<name>`.

### `cyberfighter.profile`

- `cyberfighter.profile.enable`

See the profile table above for what each value turns on by default.

### `cyberfighter.system`

Used by every host for shared system metadata.

Key options:

- `cyberfighter.system.hostname`
- `cyberfighter.system.username`
- `cyberfighter.system.userDescription`
- `cyberfighter.system.extraGroups`
- `cyberfighter.system.timeZone`
- `cyberfighter.system.locale`
- `cyberfighter.system.stateVersion`
- `cyberfighter.system.bootloader.type`
- `cyberfighter.system.bootloader.secureBoot`
- `cyberfighter.system.bootloader.efiCanTouchVariables`
- `cyberfighter.system.bootloader.luksDevice`
- `cyberfighter.system.windowsUsername`

The module also caps the systemd journal at 500M on every host
(`services.journald.settings.Journal.SystemMaxUse`, a `mkDefault`): journald's own default
is 10% of the filesystem up to 4G, which on a small server disk is space
better spent elsewhere.

#### Choosing a bootloader

`bootloader.type` is one choice, not a flag per loader, because every loader
defines `system.build.installBootLoader` -- enabling two is a conflict rather
than a combination.

| Value | Use it when |
| --- | --- |
| `systemd-boot` | Default for everything. No Secure Boot. |
| `lanzaboote` | Secure Boot wanted. Kernel, initrd and cmdline are packed into one signed image the firmware verifies directly, which is also what TPM-sealed LUKS unlocking is built on. Costs ESP space: every generation carries its own copy of the initrd, hence the built-in `configurationLimit = 10`. |
| `limine` | Secure Boot optional, and useful when a menu that can chainload another OS across disks matters -- systemd-boot only discovers Windows on its own ESP. Signing is opt-in via `secureBoot`; the chain is signed loader -> config hash enrolled into it -> checksummed kernel/initrd, rather than a firmware-verified unified image. |
| `none` | WSL and containers, where NixOS does not own the boot process. |

`secureBoot` is implied by `lanzaboote` and rejected for `systemd-boot`. Either
way it expects an sbctl PKI at `/var/lib/sbctl`, so on a new host run
`sbctl create-keys` before the first switch, then
`sbctl enroll-keys --microsoft` before turning Secure Boot on in firmware --
the Microsoft keys keep Windows bootable and let signed option ROMs (e.g. an
NVIDIA GPU) initialise.

Upstream references:

- NixOS boot options: <https://mynixos.com/search?q=boot.loader>
- NixOS user options: <https://mynixos.com/search?q=users.users>

### `cyberfighter.nix`

Repo-level Nix settings, including the shared substituters used here.

Key options:

- `cyberfighter.nix.enableDevenv`
- `cyberfighter.nix.trustedUsers`
- `cyberfighter.nix.keepOutputs`
- `cyberfighter.nix.keepDerivations`
- `cyberfighter.nix.maxJobs` — cap concurrent derivations on low-RAM hosts;
  the daemon's idle CPU/IO scheduling can't stop parallel builds from paging
  the desktop out
- `cyberfighter.nix.daemonMemoryHigh` — `MemoryHigh` for nix-daemon so the
  kernel reclaims build memory before the user session's
- `cyberfighter.nix.minFree` / `maxFree` — `min-free` / `max-free`: the
  daemon garbage-collects mid-build when the store's disk runs low. Reclaims
  dead store paths only
- `cyberfighter.nix.remoteBuilders` — `nix.buildMachines` entries; also flips
  on `distributedBuilds` and `builders-use-substitutes`. Builders are
  preferred, not required: unreachable ones fall back to local builds. See
  [DEPLOYMENT.md](DEPLOYMENT.md) for the razer-nixos → ryzn-server setup
- `cyberfighter.nix.extraOptions`
- `cyberfighter.nix.garbageCollect`
- `cyberfighter.nix.optimize`

Notes:

- When `enableDevenv = true`, the module enables the Cachix/substituter set used by this repo, including `devenv`, `jdguillot`, `nix-community`, `niri`, and `proxmox-nixos` caches.
- The module also creates a SOPS-backed GitHub access-token include for `nix.conf`.

Upstream references:

- Nix settings: <https://nix.dev/manual/nix/stable/command-ref/conf-file>
- MyNixOS Nix search: <https://mynixos.com/search?q=nix.settings>

### `cyberfighter.packages`

Shared package bundles that profiles and hosts can mix and match.

Key options:

- `cyberfighter.packages.includeBase`
- `cyberfighter.packages.includeDev`
- `cyberfighter.packages.includeDesktop`
- `cyberfighter.packages.includeVirt`
- `cyberfighter.packages.extraPackages`

Notes:

- `includeBase` is the gate for the combined package list and the `trash-empty` systemd service.
- `includeDev` defaults to `config.cyberfighter.traits.dev` — hosts declare the trait in `hosts/default.nix` instead of setting this per host.
- Base packages include a troubleshooting toolkit: `htpasswd` (Apache), `openssl`, `curl`, `bind` (dig/host), `netcat`, `socat`, `tcpdump`, `strace`.
- Development packages include tooling such as `deploy-rs`, `github-copilot-cli`, `claude-code`, `nixd`, language servers, and Node tooling.
- Desktop packages include `kitty`, `wofi`, `bitwarden-desktop`, and `1Password` GUI packages.

Upstream references:

- Environment packages: <https://mynixos.com/search?q=environment.systemPackages>
- Systemd services: <https://mynixos.com/search?q=systemd.services>

### `cyberfighter.filesystems`

Top-level file system helpers, especially for TrueNAS/CIFS mounts.

Key options:

- `cyberfighter.filesystems.truenas.enable`
- `cyberfighter.filesystems.truenas.server`
- `cyberfighter.filesystems.truenas.mounts`
- `cyberfighter.filesystems.smbCredentials`
- `cyberfighter.filesystems.extraMounts`

Notes:

- When TrueNAS mounts are enabled, the module creates SMB username/password secrets and renders `/etc/nixos/smb-secrets` through `sops-nix`.
- The repo's `razer-nixos` host uses this for personal share mounts.

Upstream references:

- NixOS file systems: <https://mynixos.com/search?q=fileSystems>
- CIFS mount options: <https://nixos.org/manual/nixos/stable/#sec-file-systems>

Example:

```nix
{
  cyberfighter.filesystems.truenas = {
    enable = true;
    server = "truenas.example.internal";
    mounts.home = {
      share = "userdata/myuser";
      mountPoint = "/mnt/truenas-home";
    };
  };
}
```

## Feature modules

### Desktop and hardware

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `desktop` | `enable`, `environment`, `displayManager`, `greeter`, `firefox` | supports `plasma6`, `plasma5`, `gnome`, `hyprland`, `niri`, or `none`; current hosts use `plasma6` and `niri`. `greeter` selects `dms` (default, the DankMaterialShell greeter from the `dank-greeter` input), `regreet`, or `tuigreet`. The `niri` environment also registers a greeter session per desktop shell (`Niri (Noctalia)`, `Niri (DankMaterialShell)`) — see [DESKTOP-STYLES.md](DESKTOP-STYLES.md) | <https://mynixos.com/search?q=services.desktopManager> |
| `graphics` | `enable`, `nvidia.enable`, `nvidia.prime.enable`, `nvidia.prime.intelBusId`, `nvidia.prime.nvidiaBusId`, `nvidia.powerManagement`, `nvidia.openDriver`, `nvidia.driverBranch`, `amd.enable` | GPU acceleration and vendor-specific tuning | <https://mynixos.com/search?q=hardware.nvidia> |
| `sound` | `enable` | PipeWire-based sound stack | <https://mynixos.com/search?q=services.pipewire.enable> |
| `fonts` | `enable` | common programming and desktop font packages | <https://mynixos.com/search?q=fonts.packages> |
| `gaze` | `enable`, `gui`, `irCamera`, `dmsLockScreen` | face authentication via the `gaze` flake input's upstream module (`gazed` daemon, PAM modules). Face-auths `sudo` and `polkit-1` by default with password fallback; `irCamera` (`usb:VID:PID`) enables hybrid RGB+IR capture; `dmsLockScreen` provides `/etc/pam.d/dankshell` for the DMS lock screen. Further tuning through `services.gaze.settings`; other PAM services opt in via `security.pam.services.<name>.gaze.enable`. Enroll with `gaze add-face`, check with `gaze doctor` | <https://gaze.gundulabs.com/guide/nixos.html> |
| `bluetooth` | `enable`, `powerOnBoot`, `extraPackages` | Bluetooth stack and helper tools | <https://mynixos.com/search?q=hardware.bluetooth.enable> |
| `printing` | `enable` | CUPS printing | <https://mynixos.com/search?q=services.printing.enable> |

### Networking and access

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `networking` | `networkmanager`, `resolved` | NetworkManager enablement, plus the DNS backend. `resolved` defaults to `networkmanager` and switches resolution to systemd-resolved instead of NetworkManager writing `/etc/resolv.conf` through openresolv (upstream's resolved module points NetworkManager at it and disables resolvconf on its own). Tailscale hosts need this: under openresolv tailscaled claims `resolv.conf` exclusively and forwards non-split queries to a snapshot of the real resolvers that nothing refreshes, so a link flap leaves every public lookup SERVFAILing until tailscaled restarts. `thkpd-pve1` opts out because its Pi-hole container publishes `0.0.0.0:53`, which collides with resolved's stub listener. | <https://mynixos.com/search?q=networking.networkmanager.enable>, <https://mynixos.com/search?q=services.resolved.enable> |
| `ssh` | `enable`, `ports`, `passwordAuth`, `permitRootLogin`, `authorizedKeys` | OpenSSH server settings | <https://mynixos.com/search?q=services.openssh.enable> |
| `tailscale` | `enable`, `useRoutingFeatures`, `acceptRoutes`, `extraUpFlags` | client and routing flags | <https://mynixos.com/search?q=services.tailscale.enable> |
| `vpn.pia` | `enable`, `autoStart`, `server`, `port`, `credentialsFile` | PIA/OpenVPN workflow; expects SOPS when credentials are secret-backed | <https://mynixos.com/search?q=services.openvpn.servers> |
| `kdeconnect` | `enable` | opens TCP+UDP 1714-1764 for KDE Connect. The daemon itself is a per-user thing and comes from the matching Home Manager module — see [HOME-MANAGER.md](HOME-MANAGER.md) | <https://mynixos.com/search?q=programs.kdeconnect.enable> |

### Packaging and applications

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `flatpak` | `enable`, `desktop`, `browsers`, `cad`, `electronics`, `gaming`, `extraPackages`, `unprivilegedRuntimeInstall` | wraps `nix-flatpak` with category toggles; every enabled category is concatenated with the host's `extraPackages` and deduped, so a host adds to the set rather than replacing it; `desktop` (Flatseal, LibreOffice, VLC, Moonlight, Warehouse) defaults to `packages.includeDesktop` and `gaming` (SGDBoop, Lutris) to `features.gaming.enable`, so either can be forced on or off per host; the root timer only updates the declared packages, so a desktop updater (KDE Discover) still handles the rest — `unprivilegedRuntimeInstall` adds a polkit rule granting `org.freedesktop.Flatpak.runtime-install` to active local sessions so a non-wheel user is not prompted for an admin password when an update pulls a new runtime branch | <https://mynixos.com/search?q=services.flatpak> |
| `cachix` | `enable` | turns on repo Cachix integration; asserts SOPS is enabled | <https://mynixos.com/search?q=nix.settings.substituters> |
| `onepassword` | `enable` | system-side 1Password integration | <https://mynixos.com/search?q=1password> |
| `vscode` | `enable` | system package integration for VS Code | <https://mynixos.com/search?q=vscode> |
| `wine` | `enable` | Wine support for Windows apps | <https://mynixos.com/search?q=wine> |
| `helixnotes` | `enable`, `package`, `syncthing.{enable,path,id,label,devices}` | HelixNotes, a local Markdown notes app (Tauri; vaults are plain `.md` folders with app state in `.helixnotes/`). `syncthing.enable` declares the vault as a folder of the `syncthing` module, which it asserts is on, and applies upstream's ignore list from `stignore` beside the module — the per-device `state.json`, `sync_state.json`, `history/` and `trash/`, which conflict when synced. Shares are declared: `devices` must name entries of `services.syncthing.settings.devices`, because syncthing-init re-posts the folder on every start and would reset shares added in the web UI. App settings (`~/.config/helixnotes/`) are device-local and never synced | <https://helixnotes.com/docs>, <https://gitlab.com/ArkHost/HelixNotes> |

### Services and infrastructure

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `docker` | `enable`, `rootless`, `enableOnBoot`, `networks` | Docker engine plus optional named bridge networks | <https://mynixos.com/search?q=virtualisation.docker.enable> |
| `compose` | `projects.<name>` (`files`, `networks`, `envFile`, `prepare`, `runtimeDirectory`, `timeout`, `extraUpFlags`, `restartTriggers`, `snapshot.{dir,days}`) | shared scaffolding for compose projects as boot-time systemd oneshots — owns the unit ordering/lifecycle invariants and a `<name>-compose` day-2 wrapper; traefik, litellm, comfyui, immich, odysseus, and paperclip declare their projects through it. With `snapshot.dir` set, a read-only btrfs snapshot of that directory is taken before every start (after `down`, so the data is quiescent) and kept `snapshot.days` days beside it in `<dir>.snapshots`: the manual rollback for an image bump whose migration went wrong (see [Immich](#immich-immich), "Rollback"); the directory has to be a subvolume (`v` tmpfiles rule), and elsewhere the step only logs. systemd owns project lifecycle end to end: containers carry `restart: "no"` so docker never restores a project at boot behind the unit's back (which would race `ExecStartPre` and start containers before secrets are staged), and `PartOf=docker.service` brings projects back with the daemon since `Requires=` propagates stop but not restart. With the NVIDIA container toolkit enabled, every project also orders after `nvidia-container-toolkit-cdi-generator.service`: a driver change restarts the generator but not docker, and a GPU project restarted in the same switch would otherwise fail with `unresolvable CDI devices` while the spec is rewritten. Units retry on failure (`on-failure`, 30s, bounded by a 5-in-600s start limit): a project that builds or pulls needs a registry, and no ordering edge expresses “the internet is up”. Trade-off of `restart: "no"`: nothing restarts a container that crashes while the unit sits `active` — docker's policy used to cover that, and now does not | <https://docs.docker.com/compose/> |
| `traefik` | `enable`, `dnsDomain`, `email`, `network`, `routes.<name>` (`host`, `port`, `url`, `auth`, `rateLimit`, `backend`, `extraHosts`, `network`), `claimedRoutes`, `dnsResolvers`, `rateLimit`, `dynamicFiles`, `secrets.*` | TLS-terminating reverse proxy as a compose project; declares its own sops secrets (name-style, `*File` escape hatches); `routes` declares a routed service once and the module renders it as docker labels (`routeLabels`/`routeLabelFiles`) or a file-provider fragment (`backend = "host"` for a host port, `"url"` for a service on another machine), owning the entrypoint/cert-resolver/middleware-chain spelling; `dynamicFiles` stays as the escape hatch for routing `routes` cannot express; `backend` defaults to `"docker"`, whose labels reach traefik only if a module attaches them, so whichever module reads `routeLabels`/`routeLabelFiles` must also name the route in `claimedRoutes` — an unclaimed docker route is a build-time assertion rather than a route that silently never appears | <https://doc.traefik.io/traefik/> |
| `cloudflared` | `enable`, `secrets.token`, `tokenFile`, `package` | remotely-managed Cloudflare Tunnel connector: an outbound-only unit (no published ports) that connects to the edge with the tunnel token from the Zero Trust dashboard, where hostnames and origin rules live. Upstream's `services.cloudflared` only supports legacy locally-managed tunnels, so this declares its own `cloudflared-tunnel` unit (`DynamicUser`, hardened) reading the token via `LoadCredential`. `secrets.token` (default `cloudflared-tunnel-token`) names the sops secret holding the token blob and the module declares it; `tokenFile` is the escape hatch that bypasses the sops declaration | <https://github.com/cloudflare/cloudflared> |
| `attic` | `enable`, `port`, `apiEndpoint`, `storage`, `localPath`, `s3.endpoint`, `s3.bucket`, `s3.region`, `retentionPeriod`, `openFirewall`, `secrets.environment`, `environmentFile` | self-hosted Nix binary cache server (`services.atticd`, monolithic); chunks go to a local path — typically an NFS mount from TrueNAS, with atticd pinned to uid 568 (`apps`) for stable NFS ownership — or an S3 bucket; one sops env file carries the RS256 JWT secret (plus `AWS_*` keys for s3); pair with a traefik `routes` entry (`backend = "host"`, `auth = "none"`) for TLS | <https://docs.attic.rs/> |
| `immich` | `enable`, `version`, `publicHost`, `dataDir`, `libraries.<label>`, `stateDir`, `storageTemplate`, `transcoding`, `transcodingDevice`, `jobConcurrency.<queue>`, `machineLearning.{urls,modelTtl,ocr,local.{enable,device,memory}}`, `memory.{server,database}`, `tailnetService.{enable,name}`, `secrets.envSecret`, `mlServer.{enable,device,port,bind,allowedClients,memory,stateDir}` | self-hosted photo/video library as a compose project (server + VectorChord Postgres + Valkey, optional local ML container) behind a traefik `routes` entry; `/data` is a NAS export, each user's originals are a separate mount bound at `/data/library/<label>` so the NAS can `mapall` writes to that user's uid, and Postgres/thumbnails stay on local disk; system settings come from a native `immich-config.yaml` (admin settings pages turn read-only); `mlServer` is the standalone GPU role for a server elsewhere, with a `DOCKER-USER` client allowlist since the ML API has no auth; see [Immich](#immich-immich) below | <https://docs.immich.app/> |
| `frigate` | `enable`, `configFile`, `stateDir`, `mediaDir`, `renderDevice`, `memory`, `shmSize`, `tls`, `publicHost`, `network.{parent,subnet,gateway,address,macAddress}`, `coral.enable`, `secrets.{envSecret,sopsFile}` | NVR with object detection as a compose project whose only interface is a macvlan on the camera VLAN, so the router, not this host, decides who reaches it (traefik included, via a `url` route to the authenticated port 8971); `config.yml` is a host-local seed copied in once, then owned by Frigate; see [Frigate](#frigate-frigate) below | <https://docs.frigate.video/> |
| `pinchflat` | `enable`, `publicHost`, `stateDir`, `stagingDir`, `downloadsDir`, `memory`, `secrets.{envSecret,sopsFile}` | Pinchflat-ngx (a maintained fork of Pinchflat) YouTube downloader as a compose project on traefik's network with no published port, so the `routes.pinchflat` docker route is the only way in; there is no login unless `secrets.envSecret` names a sops dotenv with `BASIC_AUTH_USERNAME`/`BASIC_AUTH_PASSWORD` (the app's only auth source: it has no UI for accounts), so leave it null only where everyone who can reach the hostname may control the app. The SQLite database stays on local disk in `stateDir` (snapshotted before every start; upstream warns WAL is unreliable on NFS); downloads complete in the local `stagingDir` and move to `downloadsDir`, a NAS mount the unit requires, as a whole set. CalVer image tags, so the bump hint widens `pattern=` like paperclip's | <https://github.com/TheBadFella/Pinchflat-NGX/wiki> |
| `autoReboot` | `enable`, `schedule`, `randomizedDelay`, `warningMinutes`, `postpone.{duration,max}` | takes the pending reboot a kernel bump leaves behind: a timer compares `initrd`/`kernel`/`kernel-modules` between `/run/booted-system` and the system *profile* (the same test nixpkgs' `system.autoUpgrade` makes, and the profile rather than `/run/current-system` because `--boot` moves the profile without activating) and reboots only when they differ; with sessions open it warns first via `shutdown -r +N` (which wall-broadcasts) plus a `notify-send` per graphical session, and `reboot-postpone` defers it a bounded number of times; asserts `boot.kernel.enable`, so not for WSL hosts. Does not verify the host came back — a machine cannot report its own failure to return | <https://www.freedesktop.org/software/systemd/man/systemd.timer.html> |
| `github-runner` | `enable`, `url`, `name`, `count`, `ephemeral`, `extraLabels`, `extraPackages`, `extraGroups`, `secrets.token`, `tokenFile` | native self-hosted GitHub Actions runner (`services.github-runners`); jobs share the host's `/nix/store` and nix-daemon, so there is no per-job disk budget; ephemeral by default since the repo is public — pair with "Require approval for all outside collaborators"; ephemeral runners are exempt from restart-on-switch (`restartIfChanged = false`), since a switch would cancel the job in flight — each picks up a changed unit, including a new `extraPackages` PATH, when its current job ends | <https://mynixos.com/search?q=services.github-runners> |
| `deptui-agent` | `enable`, `watches.<name>` (`repo`, `branch`/`tag`, `interval`/`cron`, `hosts.<node>` flag sets), `settings`, `listen.{enable,address,port}`, `openFirewall`, `gitCryptKeyFile`, `secrets.{listenToken,gitCryptKey}`, `groupMembers`, `addToSystemPackages` | unattended deploy-rs runner (wraps `inputs.deptui.nixosModules.deptui-agent`); polls watched repos with `git ls-remote` and deploys from a private clone; runs as its own system user whose self-generated ssh public key sits in `ssh.authorizedKeys`; a watch that sets `git_crypt_key_file = gitCryptKeyFile` gets the base64 `secrets.gitCryptKey` sops secret decoded there at activation; the optional TCP listener exposes only bearer-token-gated kick/status for CI; control socket is group-gated — `groupMembers` grants `deptui-agent status`/`kick` without sudo | <https://github.com/jdguillot/deptui> |
| `security` | `firejail` | lightweight sandboxing toggle | <https://mynixos.com/search?q=programs.firejail.enable> |
| `sops` | `enable`, `defaultSopsFile`, `sshKeyPath`, `deployUserAgeKey` | wraps `sops-nix`; can derive a user age key from the host SSH key | <https://github.com/Mic92/sops-nix> |
| `proxmox` | `enable`, `ipAddress`, `publishHostKeys.{enable,knownHostsFile,timeout}` | Proxmox VE via `proxmox-nixos`, plus the wiring a stock Debian node gets from its postinst and a NixOS node does not: root's `known_hosts` linked at the cluster file, and a boot-time oneshot that publishes this node's host keys into it under both hostname and IP; see [Proxmox](#proxmox-proxmox) below | <https://github.com/SaumonNet/proxmox-nixos> |

#### Immich (`immich`)

Photo and video library. The design goal is that the NAS, not Immich, owns
the photos: every original is an ordinary file in a human-readable tree, so
another front-end can read it later. What only Immich knows (albums, faces,
favourites, partner sharing) lives in Postgres and is covered by the nightly
dump to `dataDir/backups`. Metadata edits (dates, descriptions, ratings, tags)
are written to `.xmp` sidecars next to the originals by Immich's sidecar job.

**Storage model.** Immich writes uploads into `upload/<uuid>` (staging) and
then, with the storage template on, moves them to
`library/<storage label>/<template>`. The module binds:

| Container path | Source | Why |
| --- | --- | --- |
| `/data` | `dataDir` (NAS export) | staging, profile pictures, DB dumps, the `library/` root |
| `/data/library/<label>` | `libraries.<label>` (one NAS export per user) | that user's originals, on their own export |
| `/data/thumbs`, `/data/encoded-video` | `stateDir` (local disk) | regenerable, latency-sensitive |
| Postgres data | `stateDir/postgres` (local disk) | upstream does not support Postgres on NFS |
| Job queue (Valkey) | `stateDir/redis` (local disk) | pending jobs survive a container recreate; upstream's compose has no volume here and loses the queue on every `down`/deploy |

A per-user mount is a separate filesystem, so the staging-to-library move
fails with `EXDEV` and Immich falls back to copy-verify-delete: every upload
is written twice on the NAS. That is the price of per-user ownership.

**TrueNAS side** (outside this repo). One NFS share per mount, each
restricted to the Immich host's IP, `mapall` user/group set to the intended
owner: the `dataDir` dataset to `apps`, each library share to that person's
own uid and primary group. The container runs as root; the NAS-side `mapall`
is what makes the files land as the right user. The host mounts them as
plain `fileSystems` NFS automounts (`hosts/thkpd-pve1/configuration.nix` is
the example) and the module orders the compose unit after them with
`RequiresMountsFor`.

**Rules the layout imposes.**

- Set each user's *storage label* in the admin UI to the `libraries` key
  before that user uploads anything. The label is a path component of every
  stored file and cannot change later.
- The storage template is on from the first start (the module's config
  file). Change `storageTemplate` later only together with the "Storage
  Template Migration" job.
- Immich owns the files it writes: a delete in Immich deletes on the NAS
  once the trash window (30 days) passes, and deleting a user deletes that
  user's folder contents.
- Immich never scans `library/` for files it did not write, so a staging
  folder such as `library/<label>/_import/` is invisible to it.

**First run.** Log in, create the admin (you), create the other users, set
storage labels, enable partner sharing between them. The settings pages are
read-only while `IMMICH_CONFIG_FILE` is in use; everything there is in
`modules/features/immich/immich-config.yaml`.

**Importing an existing archive.** `immich-go` is installed on the server
host. On the NAS, move the current contents of each person's photo folder
into `<folder>/_import/` (same dataset, so a rename), then on the server host,
per user, with an API key made in that user's account settings:

```bash
# Google Takeout first: its JSON carries dates and albums EXIF often lacks.
immich-go upload from-google-photos --server https://<publicHost> --api-key <key> \
  /mnt/immich/library/<label>/_import/takeout-*.zip
# Then loose folders. Duplicates (by checksum) within a user are skipped.
immich-go upload from-folder --server https://<publicHost> --api-key <key> \
  /mnt/immich/library/<label>/_import
```

Phones come last through the mobile app, which skips anything already
uploaded. Duplicate detection is per user: the same photo in two people's
archives becomes two assets. When both people have browsed the library for a
while, snapshot the dataset and delete `_import`.

**Tailnet access.** `tailnetService.enable` publishes Immich as the
Tailscale Service `svc:<name>` at `https://<name>.<tailnet>.ts.net`, for
invited tailnet members away from the LAN. tailscaled terminates TLS with its
own cert and proxies to traefik on `127.0.0.1:443` (`https+insecure`: the
services config file only terminates TLS in front of an https backend), and a
file router matching `HostRegexp(^<name>\.[^.]+\.ts\.net$)` hands it to the
same docker service as `publicHost`. A regexp names no domain, so traefik asks
ACME for nothing and the tailnet name never enters the repo. Outside the repo:
the Service must be defined in the admin console before a host can
advertise it, the host must be tagged (`--advertise-tags`), and the tailnet
policy needs a grant to `svc:<name>` on port 443 plus approval of the host
(or an `autoApprovers.services` entry for its tag). Share links still use
`publicHost`, which resolves only on the LAN.

**Machine learning.** `machineLearning.urls` lists remote ML servers in
order; the local container (default on) is appended last as the fallback and
capped by `machineLearning.local.memory`, with models unloading after
`modelTtl` seconds idle. A GPU host runs the standalone role:
`immich.mlServer.enable` with `device = "cuda"` and `allowedClients` set to
the server's IP. Published container ports bypass the NixOS INPUT chain, so
the allowlist is an iptables chain hooked into `DOCKER-USER`. Remote ML does
smart search, face detection and OCR; face *recognition* (clustering) always
runs in the server. The ML image must match the server version, which is why
`version` is one option shared by both roles.

**Hardware acceleration.** `transcoding` and `machineLearning.local.device`
pick a service from the vendored upstream `hwaccel.*.yml` fragments via
compose `extends`; the only local edit is CDI instead of `driver: nvidia` for
the NVIDIA entries. On a host with more than one GPU set `transcodingDevice`
to the render node with the video driver (`ls -l /dev/dri/by-path`): left on
auto, Immich takes the highest-numbered node, and a wrong one fails every
transcode over to software ffmpeg.

**Sizing.** `memory.server` caps the server container, which is the API,
the job workers and every child they spawn (exiftool, ffmpeg, sharp). The
2g default is enough for a settled library; an import runs the queues at
full width and needs 4g or more, otherwise the cgroup OOM-killer restarts
the container in a loop and each restart re-queues the same jobs. The
requirement scales with library size, not just with import activity: past
~15k assets the working set reaches ~6g, and a 4g cap pages the difference
into swap before the OOM-killer takes it anyway, so budget 8g there.

`jobConcurrency` trims the per-queue worker counts on hosts that share
their cores with other work. Trim only the queues that actually burn local
CPU (`metadataExtraction`, `thumbnailGeneration`): `smartSearch` just POSTs
thumbnails to `machineLearning.urls` and waits, so on a host with remote ML
it wants a *higher* count than the default, and the ceiling is round-trip
latency rather than cores. Check `vmstat` before tuning — a host doing
everything over NFS shows a load average near its core count while user CPU
sits at ~0%, which reads as saturation but is I/O wait.

Memory that climbs with every asset during smart search, face detection or
OCR, and only drops on a restart, is not a sizing problem: v3.2.x leaked a
preview's worth per request to a remote ML server, and raising
`memory.server` only delayed the OOM kill. v3.3.0 fixed it; on the pinned
release the server sits well under 1 GiB after days of ML traffic.

**Updates.** The pin is the `immich-server` image line in `compose.yaml`;
`version` is read from it and read-only, so the ML containers and an
`mlServer` host always render the same release. Immich ships breaking
changes on minor versions and the mobile app follows the server, so bump
with the release notes: the weekly bump proposes the next release inside
v3 with those notes and a before-deploying note in the pull request
(`docs/CI.md`, "Container images"), and moves the Postgres image tag with
it when upstream's own compose file does, because the server refuses an
extension version outside its range and updates the extension one way.

**Rollback.** The compose unit snapshots `stateDir` read-only before every
start, after the previous `down`, into `stateDir.snapshots/<timestamp>`
(kept 14 days). When a bump goes wrong:

```bash
sudo systemctl stop immich
sudo mv /var/lib/immich /var/lib/immich.failed
sudo btrfs subvolume snapshot /var/lib/immich.snapshots/<timestamp> /var/lib/immich
# then put the old image back: revert the bump commit and deploy, which starts the unit
```

Reverting in git is the durable half; the deploy agent would otherwise
redeploy the new tag on its next poll. `stateDir` has to be a btrfs
subvolume for any of this: the tmpfiles rule creates one on a fresh host,
and an existing directory is converted once, with the unit stopped, by
moving it aside, creating the subvolume, and moving the contents back.

**Recovery.** `stateDir/postgres` is the only state a rebuild cannot
recreate. Restore per <https://docs.immich.app/administration/backup-and-restore>
from the newest dump in `dataDir/backups`, with the same `version`.

#### Frigate (`frigate`)

NVR with object detection. Three choices shape the module.

**Isolation by macvlan.** The container's only network is a macvlan on
`network.parent`, the camera VLAN's link, which the host carries without an
address. A host cannot talk to its own macvlan children, and docker
publishes no ports, so the NixOS firewall never sees Frigate's traffic:
every client, traefik included, reaches the container's address through the
router, and the router's rules are the access list. Traefik's
`routes.frigate` is a `url` route that leaves by the host's LAN address and
comes back in on the camera VLAN; allow exactly that source on 8971. The
container's own egress (MQTT broker, cameras on other VLANs) goes the same
way through `network.gateway`. Image pulls are the docker daemon's, on the
host's network, so the container itself needs no Internet.

**Seeded, writable config.** `configFile` (a native Frigate `config.yml`
kept in the host's folder) is copied to `stateDir/config/config.yml` by the
unit's prepare step only when that file is absent. From then on it is
Frigate's: the UI editor and mask/zone saves write it, and Frigate migrates
it itself on a version bump. The repo copy is a reference: pull UI edits
back by copying the live file over it and reviewing the diff. To re-seed,
stop the unit and move the live file aside. The seed lands in the Nix
store, so credentials and camera addresses appear only as `{FRIGATE_*}`
placeholders (Frigate substitutes them in MQTT settings, camera input
paths and go2rtc streams); the values are a dotenv under
`secrets.envSecret`, passed to the container as an `env_file`. After the
first UI save, check that the live file still holds placeholders, not the
resolved values, before pulling it back.

**Pinned to a minor line.** Frigate's 0.x minors are its breaking releases,
so the image line carries `# bump: pattern=^0\.18\.[0-9]+$` and the weekly
bump takes patch releases only. A minor upgrade is a manual change; the
unit snapshots `stateDir` (the SQLite DB and the live config) before every
start, and the rollback is the same as Immich's above with `frigate` in
place of `immich`.

Storage: `stateDir` is local disk (SQLite on NFS risks corruption);
`mediaDir` is the NAS mount for recordings, ordered with
`RequiresMountsFor` so a missing mount fails the unit instead of filling
the root filesystem. `renderDevice` is renamed to `/dev/dri/renderD128`
inside the container for VAAPI and the OpenVINO detector; on a host with
two GPUs give the `/dev/dri/by-path/` name, since renderD numbers follow
probe order. `coral.enable` binds the whole `/dev/bus/usb` live (the Coral
re-enumerates with a new device number after its firmware loads) and adds
the host udev rules.

#### Proxmox (`proxmox`)

Proxmox VE on NixOS. Most of the module is ordinary service enablement; the
part worth reading is the SSH host-key handling, because a NixOS node does
not inherit what a Debian PVE node's postinst sets up, and the failure is
both delayed and misleading.

**How PVE shares host keys.** Cluster nodes resolve each other through
`/etc/pve/priv/known_hosts`, replicated by pmxcfs. Stock nodes reach it by
symlinking `/etc/ssh/ssh_known_hosts` at it. NixOS owns that path (it points
into `/etc/static`), so the module links `/root/.ssh/known_hosts` instead —
PVE's cross-node SSH runs as root.

> Do not reach for `programs.ssh.knownHostsFiles`. It is typed `absolute
> path`, so Nix copies the file into the store at eval time and a runtime
> FUSE path fails the whole host evaluation with `access to absolute path
> '/etc/pve/priv/known_hosts' is forbidden in pure evaluation mode`.

**Why the oneshot exists.** Nothing populates that file *for* a node joined
outside `pvecm add` — PVE 9 writes only `/etc/pve/nodes/<node>/ssh_known_hosts`,
and `pvecm updatecerts` touches just that newer path. A node whose keys are
missing is reachable by no peer: cross-node API calls fail with `proxy handler
failed: Host key verification failed`, which the web UI surfaces as a generic
ticket error rather than anything about SSH.

`pve-publish-known-hosts` appends this node's ed25519 and RSA host keys on
boot, keyed under **both** the hostname and `ipAddress`. Both forms matter:
SSH by IP fails independently of SSH by name, so a name-only entry works
until something dials the IP — a partial failure that looks intermittent.
The unit is idempotent (field comparison, not `grep`, since an IP's dots are
regex wildcards), waits up to `publishHostKeys.timeout` for pmxcfs to mount
and the node to become quorate, and exits 0 rather than failing a boot that
never reaches quorum.

**Bringing a new NixOS node into an existing cluster.** The module covers the
host-key side; these steps stay manual:

1. Add the host to `hosts/default.nix` and set `cyberfighter.features.proxmox`
   (`enable`, `ipAddress`) plus `features.ssh.additionalRootKeys` with the
   other nodes' root keys.
2. Deploy, then fill in `system.hostKey` from the generated
   `/etc/ssh/ssh_host_ed25519_key.pub` — chicken-and-egg, the key has to exist
   first. `modules/core/known-hosts` then pins it fleet-wide.
3. Add this node's root key to the other hosts' `additionalRootKeys`.
4. `pvecm add` to join. Check quorum has margin first: the threshold is
   `floor(N/2)+1`, so confirm the cluster stays quorate with this node down.
5. After the join, confirm every path both ways — each node to each other, by
   name *and* by IP. A name-only pass is the failure mode above.

Cluster-wide rebuilds are one node at a time for the same reason: two nodes
down at once drops a four-node cluster below quorum and `/etc/pve` goes
read-only everywhere, not just on the nodes that left.

### AI agents

`cyberfighter.features.ai.*` groups self-hosted AI runtimes. Each one has its
own `enable`, so turning on one does not pull in the others.

The split that matters: **`ollama` serves models, everything else consumes
them.** Agents (`ai.hermes` natively, `ai.odysseus` from a container) point their
`base_url` at one shared server. Letting each agent bring its own runtime means
N copies of the weights resident on one GPU.

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `ai.ollama` | `enable`, `acceleration`, `modelsDir`, `models`, `syncModels`, `host`, `port`, `exposeToContainers`, `keepAlive`, `maxLoadedModels`, `numParallel`, `flashAttention`, `kvCacheType`, `groupMembers`, `environmentVariables` | local OpenAI-compatible inference server at `/v1` | <https://mynixos.com/search?q=services.ollama> |
| `ai.hermes` | `enable`, `configFile`, `model`, `settings`, `mcpServers`, `stateDir`, `workingDirectory`, `addToSystemPackages`, `extraPackages`, `environment`, `extraEnvironmentFiles`, `secrets.envSecret`, `secrets.sopsFile`, `apiServer.*`, `backend.*`, `container.*` | wraps `hermes-agent.nixosModules.default`; runs the Hermes gateway as a system service for a service-driven agent; a person's own agent uses the Home Manager `hermes` module | <https://hermes-agent.nousresearch.com/docs/getting-started/nix-setup> |
| `ai.litellm` | `enable`, `configFile`, `publicHost`, `port`, `stateDir`, `bridgeName`, `secrets.envSecret`, `secrets.sopsFile` | team gateway in front of Ollama: per-user keys with model allowlists, rate limits and budgets, where only OpenAI-style routes reach Ollama. Compose project (LiteLLM + Postgres for the key DB, `stateDir`) behind a traefik route; `configFile` is a native `config.yaml` pointing `api_base` at `http://host.docker.internal:<port>`; `litellm-keys` manages keys (`generate`/`update`/`block`/…). The Postgres DB under `stateDir` (keys, spend logs, budgets) is the only state a rebuild cannot recreate; see `secrets.envSecret` for the key material (the salt key must never change once the DB exists) | <https://docs.litellm.ai/docs/proxy> |
| `ai.paperclip` | `enable`, `publicHost`, `port`, `stateDir`, `bridgeName`, `disableSignUp`, `localGateway.{baseUrl,models,smallModel}`, `hermesGateway`, `secrets.envSecret`, `secrets.sopsFile` | agent org chart, tickets, budgets and review stages; compose project behind traefik; Claude via a subscription sign-in or a per-agent LiteLLM key | <https://docs.paperclip.ing> |
| `ai.odysseus` | `enable`, `src`, `patches`, `researchProbeTimeout`, `projectName`, `stateDir`, `bind`, `port`, `auth`, `allowedOrigins`, `ollamaBaseUrl`, `llmHost`, `bundledSearxng`, `searxngInstance`, `bridgeName`, `puid`, `pgid`, `extraEnv`, `secrets.envSecret`, `secrets.sopsFile` | self-hosted AI workspace; a systemd oneshot drives `docker compose` off a pinned source tree | <https://github.com/odysseus-dev/odysseus> |
| `searxng` | `enable`, `package`, `listen`, `port`, `baseUrl`, `jsonApi`, `limiter`, `openFirewall`, `exposeToContainers`, `secretKeyFile`, `settings` | host-native metasearch (lives outside `ai.*` -- the AI stack is just one client), usable on its own and as the search backend for `ai.odysseus` | <https://mynixos.com/search?q=services.searx> |
| `ai.comfyui` | `enable`, `modelsDir`, `user`, `group`, `hfTokenFile`, `models` | declarative checkpoint downloads only; the runtime itself is `ai.comfyui.server` | <https://github.com/comfyanonymous/ComfyUI> |
| `ai.comfyui.server` | `enable`, `bind`, `port`, `cliArgs`, `dataDir`, `userDataDir`, `user`, `group` | ComfyUI itself: the shared native compose.yaml rendered per host, run by a systemd oneshot (`comfyui-compose` for day-2 ops) | <https://github.com/comfyanonymous/ComfyUI> |
| `ai.comfyui.openaiApi` | `enable`, `comfyuiUrl`, `listen`, `port`, `workflows`, `freeAfterRun`, `timeout`, `exposeToContainers` | translates `/v1/images/generations` to a ComfyUI workflow run, so image clients can use ComfyUI as a model | <https://docs.comfy.org/development/comfyui-server/comms_routes> |

#### Local inference (`ai.ollama`)

`acceleration` picks a package variant (`ollama-cuda`, `-rocm`, `-vulkan`,
`-cpu`); the upstream `services.ollama.acceleration` option no longer exists.
CUDA and ROCm variants are **not** in `cache.nixos.org` -- CUDA is unfree, so
Hydra never builds them. `cyberfighter.nix` ships `cache.nixos-cuda.org` for
this reason; without a substituter that has them, a rebuild compiles Ollama
locally.

**The first switch that adds the cache cannot use it.** `nixos-rebuild` builds
before it activates, and the build runs against the previous generation's
`nix.conf`. Measured difference on `ollama-cuda`:

```text
without the cache:  2 derivations built (cuda-merged-12, ollama) + 233MB fetched
with the cache:     0 built, one 1.2GiB fetch
```

Pass it by hand for that one rebuild (see the BOOTSTRAP comment in
`modules/core/nix-settings/default.nix`), or switch twice.

VRAM is the binding constraint, and it is spent on more than weights:

```text
weights   = params x bits_per_weight / 8      Q4_K_M ~ 4.8bpw, Q6_K ~ 6.6bpw
KV cache  = 6-10GB at 64-128K context         halved by kvCacheType = "q8_0"
            scales with numParallel
desktop   = 1-2GB if a compositor shares the GPU
```

Agentic workloads are context-hungry, so a lower quantisation at high context
generally beats a higher one at low context. Pin exact tags in `models` --
a floating tag like `:30b` can change quantisation upstream and move the budget
out from under you.

`maxLoadedModels = 2` is the useful default whenever an agent uses a small
auxiliary model for side tasks (compression, title generation, tool-call
judging). With one slot, every side call evicts the primary model and pays a
multi-gigabyte reload.

`keepAlive` trades warm-start latency against handing the card back. `"-1"`
pins forever, which is right for a headless box and wrong for one that also
games.

#### Hugging Face models

Any GGUF repo on the Hub can be pulled directly, no Modelfile needed:

```bash
ollama pull hf.co/{user}/{repo}:{QUANT}     # huggingface.co also works
```

GGUF repos only -- a safetensors repo will not work. Omitting the quant tag
gets `Q4_K_M` when the repo has it, otherwise whatever Ollama considers
reasonable; always name it explicitly when VRAM is tight. Quant tags are
case-insensitive and the full `.gguf` filename works as a tag too.

Models pulled by hand persist: with `syncModels = false` (the default) the
loader unit only ever runs `ollama pull` on the declared list and never
reconciles. Pull ad hoc to evaluate, then paste the exact `ollama list` name
into `models` for reproducibility. Setting `syncModels = true` makes the next
deploy delete everything not declared.

**Gated and private repos use two different credentials**, and it is easy to set
up the wrong one:

| Path | Credential | Location |
| --- | --- | --- |
| `ollama pull hf.co/...` | Ollama's SSH key, added at <https://huggingface.co/settings/keys> | `/var/lib/ollama/.ollama/id_ed25519.pub` |
| `hf download` | token from `hf auth login` | `~/.cache/huggingface/token` |

`hf auth login` does **not** unlock `ollama pull`. Note also that the pubkey
lives in the *service* user's home (`services.ollama.home`), not yours -- HF's
own docs say `~/.ollama/`, which is wrong here -- and it only exists after the
service has started once.

When only the token route is available, download and register manually:

```bash
hf download {user}/{repo} {file}.gguf --local-dir .
printf 'FROM ./%s.gguf\n' {file} > Modelfile
ollama create {name} -f Modelfile
```

#### Reaching the server from containers

`exposeToContainers = true` binds `0.0.0.0` and opens the port on every
bridge registered in `cyberfighter.features.docker.containerBridges`
**only** (docker0 plus each compose module's published bridge). This is not
`networking.firewall.allowedTCPPorts`, which would expose an unauthenticated
inference server to the whole LAN.

It is needed because inside a container `127.0.0.1` is the container's own
loopback, not the host, so a loopback-bound server is unreachable no matter what
the client config says.

Native host clients should still use loopback. Hermes in particular: upstream's
`runtime_provider.py` only trusts a configured `base_url` to back bare `custom`
provider resolution when the host is loopback.

#### Two configuration modes

`configFile` defaults to `null`: `config.yaml` is generated from `model`,
`settings` and `mcpServers`, deep-merged with runtime edits on disk.

Point `configFile` at a host's own YAML to install it verbatim as
`$HERMES_HOME/config.yaml` instead -- the whole agent behaviour then lives in
one readable file (see `hosts/ryzn-server/hermes-config.yaml`). In that mode
upstream ignores `settings` entirely, so `model`, `settings` and `mcpServers`
are rejected by an assertion -- edit the YAML instead.

Everything outside `config.yaml` (state dir, backend, container mode, secrets)
works the same in both modes.

#### Pointing Hermes at a local model

Upstream routes every OpenAI-compatible endpoint through one provider profile,
`custom` (aliases: `ollama`, `local`, `vllm`, `llamacpp`). It takes no API key
and requires an explicit `base_url`:

```yaml
model:
  default: "qwen3-coder:30b-a3b-q4_K_M"
  provider: "custom"
  base_url: "http://127.0.0.1:11434/v1"
  context_length: 65536

providers:
  custom:
    request_timeout_seconds: 600
```

Two settings that are easy to get wrong:

- **`context_length` must be set by hand.** Upstream normally auto-detects it
  and says so, but names this exact case as the exception: a local server with a
  custom `num_ctx`. Auto-detection reads the model's *native* window, not the KV
  cache the GPU can hold, so Hermes compresses too late and then overflows VRAM.
- **`request_timeout_seconds` needs raising.** The first request after an idle
  unload pays a multi-gigabyte read from disk into VRAM before the first token.
  Cloud-tuned defaults give up before that finishes.

Auxiliary tasks can run on a second, much smaller local model via
`auxiliary.<task>.provider = "main"`. Upstream marks non-OpenRouter/Nous
auxiliary providers as experimental, and sanctions exactly this split: text-only
tasks (compression, titles) on the local endpoint, vision left on `"auto"`
because it needs a multimodal model.

#### Secrets

`secrets.envSecret` (default `"hermes-env"`) names a key in the SOPS file holding
a dotenv blob, which sops-nix decrypts and the module appends to
`$HERMES_HOME/.env`:

```yaml
# secrets/secrets.yaml
hermes-env: |
  ANTHROPIC_API_KEY=sk-ant-...
  OPENROUTER_API_KEY=sk-or-...
```

The module declares the `sops.secrets` entry itself, so the host only needs
`cyberfighter.features.sops.enable = true`. API keys must never go in
`config.yaml`, `settings`, or `environment` -- those all land in the
world-readable Nix store.

#### Personal use runs as the user (`cyberfighter.features.hermes`)

Upstream's CLI no longer runs sessions itself: it attaches to the gateway's
socket and refuses (`unsafe_control_path`) unless the caller's uid owns
`HERMES_HOME`. A system gateway under its own user therefore cannot back a
person's interactive use, and sharing its home through a group is no longer
possible. A person's agent runs through the Home Manager module instead (see
[HOME-MANAGER](HOME-MANAGER.md)); this NixOS module is for a gateway that only
services drive, operated with `sudo -u hermes -H hermes`.

#### Backend and container mode

`backend.mode` (`none`/`serve`/`dashboard`) starts a second unit,
`hermes-backend`, serving `/api/ws` and `/api/pty` for Hermes Desktop, plus the
admin panel in `dashboard` mode. Binding to a non-loopback address turns on the
auth gate, so set `backend.sessionTokenSecret` too (the module warns if you do
not). `backend.waitFor = "interface"` with `backend.interfaceName = "tailscale0"`
avoids the boot race against `tailscaled`.

`container.enable = true` runs the gateway in an Ubuntu OCI container with a
persistent writable layer, so the agent can `apt`/`pip`/`npm` install things that
survive restarts. Upstream forbids combining it with a backend.

#### Service management

```bash
systemctl status hermes-agent
journalctl -u hermes-agent -f
```

Mutating CLI commands (`hermes setup`, `hermes config edit`) are blocked on
Nix-managed installs; change the Nix config and rebuild instead.

#### ComfyUI as an image model (`ai.comfyui.openaiApi`)

Odysseus, and anything else built for `gpt-image`/`dall-e`, expects an image
*model* behind `POST /v1/images/generations`. ComfyUI expects `POST /prompt`
with a workflow graph. Nothing upstream bridges the two -- every "ComfyUI +
OpenAI" project goes the other way, adding nodes that *call* OpenAI -- so this
module ships a small stdlib-only shim (`comfyui-openai-shim.py`) as a systemd
unit.

Native, not another container: it holds no state, reaches ComfyUI on loopback,
and exists precisely so a second diffusion runtime never lands on the same GPU.

**Be clear about the tradeoff.** A ComfyUI graph gets flattened to
prompt-in/image-out. Anything a workflow does beyond that -- ControlNet, LoRA
stacks, upscale chains, custom nodes -- is invisible to the caller. `workflows`
is how you get that expressiveness back: one file per exposed model, and the
attribute name is the model id clients select.

Workflow files are ComfyUI's **API format** -- "Save (API Format)" in the web
UI, not the editor format the canvas saves by default. Build the graph in
ComfyUI, verify it renders, then export. Placeholders are substituted
structurally after the JSON is parsed, so an input whose value is exactly one of
these is replaced, with no escaping to get wrong:

```text
"%PROMPT%"  "%NEGATIVE%"  "%SEED%"  "%WIDTH%"  "%HEIGHT%"  "%BATCH%"
```

The graph must end in `SaveImage` -- that is what puts the result in ComfyUI's
history for the shim to read back, and it also drops the image in your normal
output directory.

The default workflow drives `flux1-schnell-fp8.safetensors`, which carries its
own CLIP and VAE, so `CheckpointLoaderSimple` is the whole loader story. A GGUF
stack needs its own file: `UnetLoaderGGUF` plus separate `DualCLIPLoader` and
`VAELoader` nodes. Note `EmptySD3LatentImage`, not `EmptyLatentImage` -- Flux
latents are 16-channel and the SD-era node emits 4.

Wiring into Odysseus: add it as a model endpoint with **model type = image**,
base URL `http://host.docker.internal:7860/v1`, then set it as `image_model` in
settings. `exposeToContainers` opens the port on the registered container
bridges only -- same reasoning as `ai.ollama`, and for the same reason it is
not `allowedTCPPorts`.

```bash
curl -s localhost:7860/v1/models          # exposed workflow names
systemctl status comfyui-openai-shim
```

##### VRAM: `freeAfterRun` is load-bearing

ComfyUI keeps a checkpoint resident in VRAM indefinitely after a run. On a card
it shares with Ollama that is not a cache, it is a leak. Measured here: a single
Flux generation left **17.5GB pinned with an empty queue**, after which Ollama
could not load a 19GB model at all --

```text
ollama[1286]: Load failed ... timed out waiting for llama-server to start
```

-- and every Odysseus chat turn failed, with nothing in Odysseus's own logs to
explain why.

`freeAfterRun` (on by default) calls ComfyUI's `POST /free` after every run,
including a run that failed *after* loading the checkpoint, which holds just as
much. Measured across one generation:

```text
before  1,445 MiB
peak   16,549 MiB
after   1,445 MiB      # without freeAfterRun this stays at ~17.5GB
```

The cost is a cold checkpoint read on the next image -- about 25s of a 29s
512x512 schnell run. Same trade as `ai.ollama.keepAlive`, for the same reason:
on a box that also games and serves LLMs, no single runtime gets to pin the GPU.
Turn it off only where ComfyUI owns the card.

The reverse direction is not automatic. `keepAlive` holds Ollama's ~19GB for 30
minutes after an agent session, and a Flux checkpoint will not fit alongside it
-- wait for the unload, or lower `keepAlive`, before generating.

Generations are serialised behind one lock. ComfyUI executes one graph at a time
regardless, and it is what stops a `/free` for one request from unloading the
model underneath another.

#### SearXNG (`searxng`)

A metasearch engine, run natively via `services.searx` rather than in a
container. It is both a website you point a browser at and the search backend
`ai.odysseus` queries -- that dual role is the whole reason it exists as its own
module rather than living inside Odysseus.

Odysseus bundles a SearXNG container of its own, and it works. The reason to
prefer this one is ownership: the bundled instance lives and dies with the
compose project, so an `src` bump or a `systemctl stop odysseus` takes search
down with it, and its `settings.yml` comes from upstream's source tree plus a
named volume rather than from this repo. Running one natively inverts that --
search is a service, and Odysseus is a client of it (`bundledSearxng = false`).

**`jsonApi` is the setting that matters.** Upstream serves `formats: [html]`
only, and every programmatic client needs `json`. Get it wrong and the failure
is silent in the worst way: the web UI keeps working perfectly while API callers
get a bare 403. This one line is the entire reason Odysseus ships a custom
`settings.yml` with its bundled container.

Exposure is scoped the same way `ai.ollama` does it, and for the same reason:

- `openFirewall` puts `port` on the LAN and binds 0.0.0.0. SearXNG has no
  authentication, so that is a trusted-network-only call.
- `exposeToContainers` opens `port` on every bridge registered in
  `cyberfighter.features.docker.containerBridges` (compose modules publish
  theirs). Unlike Docker's published ports, this direction *does* traverse
  INPUT -- a container reaching the host via `host.docker.internal` arrives on
  its own bridge, so without a hole there the packet is dropped.

`baseUrl` is worth setting for anything past loopback. It is what SearXNG stamps
into the OpenSearch descriptor -- what makes "add to browser search engines"
work -- and into image-proxy links; left unset those point at localhost and only
resolve on the host itself.

`limiter` (rate limiting and bot detection, which pulls in a local Redis) is off
by default and should usually stay off here. It exists to keep scrapers off a
*public* instance and cannot tell them apart from your own API clients, so
turning it on without adding those clients to the limiter's pass list is the
normal way JSON search starts returning 429 to Odysseus.

The `server.secret_key` signs session cookies and must not go in the
world-readable store. `secretKeyFile` takes a SOPS-managed environment file
defining `SEARXNG_SECRET_KEY`; left null, a key is generated on first start at
`/var/lib/searxng/secret-key.env` and reused. That is host-local state -- a
rebuilt machine gets a new one, which only invalidates sessions.

Note that `configureUwsgi` is left false, so this runs SearXNG's built-in HTTP
server. Upstream calls uWSGI unnecessary for LAN or local-only use; the tradeoff
to know is that the built-in server logs every query.

#### Odysseus (`ai.odysseus`)

A self-hosted AI workspace -- chat, agents, deep research, documents, email,
notes, calendar -- bundling ChromaDB, SearXNG and ntfy alongside itself.

Upstream publishes **no image and no release tags**, so `build: .` off a source
tree is the supported install. The module pins that tree with `fetchFromGitHub`
(`main`, upstream's curated branch; `dev` is the default and moves faster) and a
systemd oneshot runs `docker compose up -d --build`. Same call as ComfyUI: a bad
upstream commit can never block a `nixos-rebuild`, and the image tag -- here, the
`src` rev -- is the only version pin.

`src` is the sole thing to bump:

```bash
nix-prefetch-url --unpack https://github.com/odysseus-dev/odysseus/archive/<rev>.tar.gz
nix hash convert --to sri --hash-algo sha256 <output>
```

Two details the compose invocation depends on:

- **`-p odysseus`.** The project directory is a store path, so without an
  explicit project name every `src` bump renames the project and orphans its
  named volumes (`odysseus_chromadb-data`, `odysseus_searxng-data`).
- **`bridgeName`.** Compose would name its bridge `br-<random>`, and the
  firewall hole `ai.ollama` opens is per-interface. `host-gateway` resolves to
  `docker0`'s address, but the packet still *arrives* on the compose bridge, so
  `exposeToContainers`' `docker0` rule never matches it. The module pins the
  interface name and opens `ai.ollama.port` on it.

`ollamaBaseUrl` defaults to `http://host.docker.internal:<port>/v1` whenever
`ai.ollama` is enabled with `exposeToContainers`. The `/v1` suffix is required;
the bare root 404s.

**Environment reaches the container through the override, not `--env-file`.**
Compose's `--env-file` only feeds *interpolation*: a key that upstream's
`environment:` block does not already list stops at compose and never reaches
the process. The generated override re-declares every non-compose key for that
reason -- without it, `extraEnv` would silently do nothing.

##### Patches

`patches` applies to `src` before the image is built, via `applyPatches`. Kept
separate from `src` so pointing that at a working clone keeps them, and so
dropping one when it lands upstream is a one-line change rather than a re-pin.
Each file carries its upstream issue in a header comment.

The default one fixes **deep research against a local model**. Upstream probes
the endpoint before starting research (`src/research_handler.py`, a `"hi"` with
`max_tokens=5`) using a hardcoded `timeout=15, max_retries=1`. A cold model load
loses that race, so research fails outright unless an earlier chat happened to
warm the model -- measured here, a cold `qwen3-coder:30b-a3b-q4_K_M` takes
**~40s** to page into VRAM, against a 15s budget. Chat has no such probe, which
is exactly why "say hello first, then research" works.

That is upstream [#4620](https://github.com/odysseus-dev/odysseus/issues/4620),
still open; PR #4628 proposed this same fix and was closed unmerged. The patch
makes the value read `ODYSSEUS_RESEARCH_PROBE_TIMEOUT`, which
`researchProbeTimeout` sets (default 180). Size it against a *cold* load, not a
warm one.

A related trap when debugging this: `DEAD_HOST_COOLDOWN = 20.0` in
`src/llm_core.py` marks a host dead after a connect failure and fast-fails
everything to it for 20s, so an immediate retry also goes nowhere.

##### Dropping the bundled SearXNG

`bundledSearxng = false` removes the SearXNG container from the compose project
and points `SEARXNG_INSTANCE` at something else -- `searxng` on the host by
default, or `searxngInstance` explicitly. ChromaDB and ntfy are untouched.

Upstream ships no switch for this: the service carries no profile, and odysseus
waits on its healthcheck unconditionally. So the override does it with two YAML
tags, both required:

- **`depends_on: !override`** on the odysseus service. Compose *merges*
  `depends_on` across files rather than replacing it, so removing the service
  without also replacing this map fails the project outright with `depends on
  undefined service searxng` -- it never even renders.
- **`searxng: !reset null`**, which removes the service entirely. List-valued
  keys like `ports:` concatenate across files, so there is no way to neutralise
  the service piecemeal.

The now-unreferenced `searxng-data` volume drops out of the rendered config on
its own; the named volume stays on disk until removed by hand.

Two traps worth stating. The bundled container publishes `127.0.0.1:8080`, which
collides with `searxng` on its default port -- there is an assertion for that
pairing. And Odysseus stores a `search_url` in its own settings that wins over
`SEARXNG_INSTANCE` whenever it is non-empty, so a value set in the UI silently
overrides anything configured here; leave that field blank to defer to Nix.

Ports: the UI on `bind`:`port`, and loopback-only `8100` (ChromaDB), `8080`
(SearXNG, when bundled) and `8091` (ntfy). Docker publishes these with its
own DNAT rules, which never traverse the INPUT chain `networking.firewall`
manages -- `bind` and `auth` are the whole access-control story.

The first admin password is printed once:

```bash
journalctl -u odysseus | grep -i password
# same project, for everything else -- needs root, like the unit itself
sudo odysseus-compose logs -f
sudo odysseus-compose exec odysseus sh
```

#### Paperclip (`ai.paperclip`)

[Paperclip](https://github.com/paperclipai/paperclip) is the management
surface over the rest of this stack: an org chart of agents, tickets with
atomic checkout, heartbeats, per-agent budgets, and review stages the runtime
enforces (an executor's `done` is intercepted and handed to a reviewer, who
approves or requests changes). It never calls a model itself -- each agent is
a harness (Claude Code, opencode, Hermes) that Paperclip wakes, so which model
does what is decided by which agent gets the ticket.

The module runs upstream's `docker/docker-compose.yml` shape (server +
`postgres:17-alpine`) with the published `ghcr.io/paperclipai/paperclip` image
pinned by tag, in `authenticated`/`private` mode, behind a traefik route
(`publicHost`, `chain-no-auth`: Paperclip has its own login). The server also
publishes `127.0.0.1:<port>` for the host-side Hermes gateway's callbacks.
Telemetry (`PAPERCLIP_TELEMETRY_DISABLED`, `DO_NOT_TRACK`), the announcements
feed and Claude Code's non-essential traffic are switched off in the compose
file, and `PAPERCLIP_SECRETS_STRICT_MODE` forces agent API keys to be secret
references rather than inline values.

State is `stateDir` (default `/var/lib/paperclip`): `postgres/` and `data/`
(`PAPERCLIP_HOME`, holding the secrets master key, uploads and agent
workspaces). Paperclip's encrypted secrets restore only with both the
database and that key, so one `snapshot.dir` covers the pair.

The image tag is CalVer (`2026.1012.0`). The weekly bump's derived pattern
freezes the first number, which here is the year, so the `# bump:` comment
widens it to `^[0-9]+\.[0-9]+\.[0-9]+$` (stable tags, no `-cloud`).

##### Local models for OpenCode agents (`localGateway`)

Paperclip `2026.1012.0` has no custom-gateway AI connection (it validates API
keys against fixed provider endpoints), so the module registers LiteLLM as an
OpenCode provider in the server env instead: `PAPERCLIP_OPENCODE_PROVIDERS`
names a `litellm` provider at `localGateway.baseUrl`, keyed by
`PAPERCLIP_LITELLM_KEY` from `paperclip-env`. The opencode_local adapter
falls back to the server env when an agent sets none, so every OpenCode agent
-- including workers the CEO hires, which cannot be given arbitrary env --
selects `litellm/team-coder` or `litellm/team-small` with no per-agent setup.
`PAPERCLIP_OPENCODE_SMALL_MODEL` pins OpenCode's helper model to a served one.
The key is visible to every process in the container; it names local models
only.

##### Claude: subscription or LiteLLM (per agent)

Nothing sets `ANTHROPIC_BASE_URL` container-wide. Claude Code honours it
whatever the credential, so a container-wide proxy URL also sent agents on a
managed Claude connection (subscription signed in through the UI) to LiteLLM:
the sign-in succeeded and every run then failed, because the proxy does not
accept an Anthropic OAuth token. Subscription agents therefore talk to
Anthropic directly.

A `claude_local` agent that should be metered by LiteLLM instead sets
`ANTHROPIC_BASE_URL=http://litellm:4000` (proxy root, no /v1; the litellm
container by name over the shared traefik network -- no host firewall hole)
in its own env, and authenticates with a LiteLLM virtual key bound to that
agent alone as a Paperclip secret. LiteLLM's `claude-verify` route
(`hosts/ryzn-server/litellm-config.yaml`) holds the real Anthropic key, so
the key's model allowlist decides who can reach that route, its `--budget`
caps spend independently of Paperclip's own budgets, and
`litellm-keys block <key>` is the kill switch.

```bash
# on ryzn-server: a key that can name only the cloud route, $15 per 30 days
sudo litellm-keys generate paperclip-claude --models claude-verify --budget 15 --budget-duration 30d
# the key for local OpenCode agents: PAPERCLIP_LITELLM_KEY in paperclip-env
sudo litellm-keys generate paperclip-local --models team-coder,team-small
```

##### Hermes as a worker (`hermesGateway`)

Needs the system `ai.hermes` gateway, i.e. a Hermes only services drive.
ryzn-server leaves it off: its Hermes is personal and runs as the user, and
a worker that can reach it would inherit everything that user can do.

The `hermes_gateway` adapter calls a running Hermes API server
(`POST /v1/runs` + SSE), so Hermes keeps its own tools, memory and
local-model config and Paperclip only dispatches tickets. Hermes runs
natively and Paperclip in a container, so loopback is not shared:
`ai.hermes.apiServer.enable` binds the API server on `0.0.0.0` and
`hermesGateway = true` opens its port on `br-paperclip` only (the LAN and the
tailnet are still firewalled). The API server stays off until `API_SERVER_KEY`
(16+ characters) is in `hermes-env`.

The adapter refuses plain HTTP to anything but loopback unless the agent's
config sets `dangerouslyAllowInsecureRemoteHttp: true`. Set it: the hop is
`host.docker.internal` across a local bridge and never leaves the kernel. The
alternative the adapter wants, HTTPS through a reverse proxy, would put an API
that runs terminal commands as the hermes user on the LAN-facing traefik --
a strictly larger exposure than the flag. Two keys stay distinct:
`API_SERVER_KEY` (Paperclip -> Hermes) and the agent key Hermes claims after
approval (Hermes -> Paperclip, at `http://127.0.0.1:3100`).

##### Intended org chart

- **CEO:** `claude_local` on a Claude connection signed in during onboarding.
  It plans, hires and delegates; enable board approval for hires so it cannot
  bind a company secret to a new agent unreviewed.
- **Workers:** `opencode_local` on `litellm/team-coder` (see `localGateway`).
- **Credentialed workers:** each gets only the secrets you bind to it -- the
  CEO cannot bind arbitrary secrets on hires. Git access, for example, is a
  Forgejo bot-account token as a Paperclip secret plus `GIT_CONFIG_*` env
  that turns it into a credential helper, so nothing lands on disk.
  Hermes is not a worker: it runs as the user (`hermesGateway` stays off).
- **Reviewer:** a `claude_local` agent, model `claude-verify`, with only the
  `paperclip-claude` key bound. It is the review-stage participant on the
  worker's issues, so it reads finished work and never executes it.
- **Visibility:** this edition has no issue-level privacy -- every agent in a
  company can read all of its issues, comments and work products, so anything
  a worker writes reaches the Claude agents' context. Secret values are never
  returned by the API. Agents run in the server container as the same user, so
  shell-capable agents share its reach; the `low_trust_review` preset contains
  an agent only on a sandbox execution environment.
- **Cost:** a monthly budget on the reviewer agent in Paperclip, and the
  LiteLLM key budget underneath it as the hard cap.

##### First run

After `paperclip-env` (and the `litellm-env` addition in [SOPS](SOPS.md)) is
in place and the host is deployed:

1. DNS: point the `PAPERCLIP_PUBLIC_HOST` name at the host, as for other
   traefik routes. Do not add it to the Cloudflare tunnel.
2. Open the URL, sign up, choose **Claim this instance**. Then set
   `disableSignUp = true` and redeploy.
3. Onboarding creates the company and asks for a model source (Claude,
   OpenAI or Grok only). Sign in there for the CEO, then turn on board
   approval for new hires.
4. Mint `paperclip-local`, add it to `paperclip-env` as
   `PAPERCLIP_LITELLM_KEY`, and deploy. OpenCode agents then use
   `litellm/team-coder`; the CEO can hire them without extra config.
5. Optional: create the reviewer (`claude_local`, model `claude-verify`, cwd under
   `/paperclip/workspaces/`), env: `ANTHROPIC_BASE_URL=http://litellm:4000`,
   `ANTHROPIC_API_KEY` from the `paperclip-claude` secret, and
   `ANTHROPIC_DEFAULT_HAIKU_MODEL`, `ANTHROPIC_DEFAULT_SONNET_MODEL`,
   `ANTHROPIC_DEFAULT_OPUS_MODEL` all set
   to `claude-verify` (Claude Code's background calls otherwise name models
   the key cannot reach). Set its monthly budget. **Test Environment**
   should pass the hello probe.
6. Per-worker credentials: add each token in **Company Settings > Secrets**
   and bind it in that agent's env only. For Forgejo:
   `FORGEJO_TOKEN` (secret ref), `GIT_CONFIG_COUNT=1`,
   `GIT_CONFIG_KEY_0=credential.https://<forgejo-host>.helper`,
   `GIT_CONFIG_VALUE_0=!f() { echo username=<bot>; echo "password=$FORGEJO_TOKEN"; }; f`.
7. Optionally put an execution policy with a review stage (participant: the
   reviewer) on the projects or issues the workers take.

```bash
sudo paperclip-compose logs -f server
sudo paperclip-compose exec server npx paperclipai doctor
curl -s http://127.0.0.1:3100/api/health
```

### Gaming and game hosting

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `gaming` | `enable`, `steam.enable`, `steam.remotePlay`, `steam.localNetworkGameTransfers`, `steam.gamescopeSession`, `gamemode`, `mangohud`, `protonup`, `extraPackages` | desktop gaming stack | <https://mynixos.com/search?q=programs.steam.enable> |
| `sunshine` | `enable`, `capture`, `encoder`, `csrfAllowedOrigins`, `openFirewall`, `keepDisplayOn`, `settings` | Sunshine game-stream host for Moonlight (wraps `services.sunshine`). `capture` defaults to `kms`, which reads the DRM scanout framebuffer with no compositor consent dialog and can grab the lock screen — the right backend for a headless seat (a dummy plug); on an NVIDIA host the package is rebuilt with `cudaSupport` so `encoder` (default `nvenc`) is hardware-encode rather than software x264, which `keepDisplayOn` (default on when `capture = "kms"`) protects by stopping Plasma's power management from dropping the CRTC a KMS capture needs. `csrfAllowedOrigins` whitelists the `https://host:47990` web-UI origin so the panel is reachable beyond localhost; `settings` merges extra `sunshine.conf` keys (e.g. `back_button_timeout`) — the config is declarative, so changes made in the web UI do not persist. The user unit carries `ConditionUser` for the host's primary user: upstream wants it by `default.target`, so any other lingering user manager would otherwise start its own instance at boot and take the ports. Pairs with `gaming`'s `steam.gamescopeSession` on a Big Picture stream target | <https://github.com/LizardByte/Sunshine> |
| `gameserver` | `enable`, `ludusavi.enable`, `ludusavi.schedule`, `ludusavi.path`, `ludusavi.games`, `ludusavi.roots`, `ludusavi.customGames` | backup-aware game server plumbing | <https://mynixos.com/search?q=systemd.timers> |
| `gameserver.astroneer` | `enable`, `serverName`, `gamePort`, `maxPlayers`, `autoSaveInterval`, `openFirewall`, `publicIpFile`, `serverPasswordFile` | AstroTuxLauncher-based Astroneer server | <https://github.com/CreeperHost/AstroTuxLauncher> |
| `gameserver.playit` | `enable`, `package`, `secretPath` | Playit tunnel helper module; note that `vm-gameserver-nix` currently uses `services.playit` directly in the host config | <https://mynixos.com/search?q=playit> |

## Practical examples

### Desktop host

```nix
{
  cyberfighter = {
    # profile and identity default from the host's hosts/default.nix entry
    nix.trustedUsers = [ "root" "myuser" ];

    features = {
      desktop = {
        environment = "plasma6";
        firefox = true;
      };

      graphics.enable = true;
      docker.enable = true;
      tailscale.enable = true;

      sops = {
        enable = true;
        defaultSopsFile = ../../secrets/secrets.yaml;
      };
    };
  };
}
```

### Minimal server

```nix
{
  cyberfighter = {
    # profile and identity default from the host's hosts/default.nix entry

    features = {
      ssh = {
        enable = true;
        passwordAuth = false;
        permitRootLogin = "no";
      };

      docker.enable = true;
      tailscale.enable = true;
      sops.enable = true;
    };
  };
}
```

### Astroneer game server

```nix
{
  cyberfighter.features.gameserver = {
    enable = true;
    ludusavi.enable = true;

    astroneer = {
      enable = true;
      serverName = "my-astroneer-server";
      gamePort = 10806;
      maxPlayers = 8;
      openFirewall = true;
      secrets = {
        publicIp = "playit-tunnel-ip";
        serverPassword = "astroneer-server-password";
      };
    };
  };
}
```

## Where to set things

- Put host-specific values in `hosts/<name>/configuration.nix`
- Keep reusable behaviour in `modules/`
- Register metadata in `hosts/default.nix`
- Export hosts and deploy nodes from `flake.nix`

For host-level examples, see [`HOSTS.md`](HOSTS.md). For deployment and first-time installs, see [`DEPLOYMENT.md`](DEPLOYMENT.md).
