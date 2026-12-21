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
│   ├── profiles/
│   ├── system/
│   ├── users/
│   └── nix-settings/
└── features/
    ├── 1password/
    ├── ai/
    │   ├── odysseus/
    │   └── ollama/
    ├── bluetooth/
    ├── cachix/
    ├── desktop/
    ├── docker/
    ├── filesystems/
    ├── flatpak/
    ├── fonts/
    ├── gameserver/
    ├── gaming/
    ├── gaze/
    ├── graphics/
    ├── helixnotes/
    ├── kdeconnect/
    ├── networking/
    ├── packages/
    ├── proxmox/
    ├── searxng/
    ├── sops/
    ├── sound/
    ├── ssh/
    ├── sunshine/
    ├── syncthing/
    ├── tailscale/
    ├── traefik/
    ├── vpn/
    └── vscode/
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
- `cyberfighter.system.extraGroups`
- `cyberfighter.system.stateVersion`
- `cyberfighter.system.bootloader.type`
- `cyberfighter.system.bootloader.secureBoot`
- `cyberfighter.system.bootloader.configurationLimit`
- `cyberfighter.system.bootloader.luksDevice`

Time zone (`America/Los_Angeles`), locale (`en_US.UTF-8`) and
`boot.loader.efi.canTouchEfiVariables` are fixed in the module; the first and
last are `mkDefault`, so a host overrides them through the upstream option.
The primary user's full name is `users.users.<name>.description`.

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

- `cyberfighter.nix.enableDevenv` — installs `devenv`
- `cyberfighter.nix.trustedUsers` — defaults to `root` plus the host's
  primary user
- `cyberfighter.nix.remoteBuilders` — `nix.buildMachines` entries; also flips
  on `distributedBuilds` and `builders-use-substitutes`. Builders are
  preferred, not required: unreachable ones fall back to local builds. See
  [DEPLOYMENT.md](DEPLOYMENT.md) for the razer-nixos → ryzn-server setup
- `cyberfighter.nix.extraOptions`

Notes:

- The substituter set (attic, `devenv`, `jdguillot`, `nix-community`,
  `proxmox-nixos`, CUDA), weekly garbage collection, store optimisation and
  `keep-outputs = false` are fixed in the module.
- Per-host tuning uses the upstream options directly: `nix.settings.max-jobs`
  and nix-daemon's `MemoryHigh` on a low-RAM host (razer-nixos),
  `nix.settings.min-free`/`max-free` where the store's disk can fill
  mid-build (ryzn-server).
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
- `cyberfighter.filesystems.truenas.mounts`

Notes:

- When TrueNAS mounts are enabled, the module creates SMB username/password secrets and renders `/etc/nixos/smb-secrets` through `sops-nix`. The server name is fixed in the module.
- Other mounts go through `fileSystems` directly.
- The repo's `razer-nixos` host uses this for personal share mounts.

Upstream references:

- NixOS file systems: <https://mynixos.com/search?q=fileSystems>
- CIFS mount options: <https://nixos.org/manual/nixos/stable/#sec-file-systems>

Example:

```nix
{
  cyberfighter.filesystems.truenas = {
    enable = true;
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
| `desktop` | `enable`, `environment`, `displayManager`, `greeter`, `firefox` (default on) | supports `plasma6`, `plasma5`, `gnome`, `hyprland`, `niri`, or `none`; current hosts use `plasma6` and `niri`. `greeter` selects `dms` (default, the DankMaterialShell greeter from the `dank-greeter` input), `regreet`, or `tuigreet`. The `niri` environment also registers a greeter session per desktop shell (`Niri (Noctalia)`, `Niri (DankMaterialShell)`) — see [DESKTOP-STYLES.md](DESKTOP-STYLES.md) | <https://mynixos.com/search?q=services.desktopManager> |
| `graphics` | `enable`, `nvidia.enable`, `nvidia.open`, `nvidia.prime.enable`, `nvidia.prime.mode`, `nvidia.prime.intelBusId`, `nvidia.prime.nvidiaBusId`, `nvidia.powerManagement`, `nvidia.driverBranch` | GPU acceleration and vendor-specific tuning. `nvidia.open` (default `true`) picks NVIDIA's open kernel modules, which need Turing or newer; Pascal and older set it `false` with `driverBranch = "legacy_580"`, the last branch that supports them. `nvidia.prime.mode` is `sync` (default: dGPU always on) or `offload` (iGPU drives the display, `nvidia-offload` runs an app on the dGPU) | <https://mynixos.com/search?q=hardware.nvidia> |
| `sound` | `enable` | PipeWire-based sound stack | <https://mynixos.com/search?q=services.pipewire.enable> |
| `fonts` | `enable` | common programming and desktop font packages | <https://mynixos.com/search?q=fonts.packages> |
| `gaze` | `enable`, `rgbCamera` | face authentication via the `gaze` flake input's upstream module (`gazed` daemon, PAM modules). Face-auths `sudo` and `polkit-1` by default with password fallback; `rgbCamera` pins the RGB node; the module always provides `/etc/pam.d/dankshell` for the DMS lock screen. The GUI (`services.gaze.gui.enable`), an IR camera (`settings.cameras.ir` as `usb:VID:PID` plus `emitter_enabled`) and further tuning go through `services.gaze` directly; other PAM services opt in via `security.pam.services.<name>.gaze.enable`. Enroll with `gaze add-face`, check with `gaze doctor` | <https://gaze.gundulabs.com/guide/nixos.html> |
| `bluetooth` | `enable`, `blueman` | Bluetooth stack and helper tools; `blueman` defaults off under niri, whose shells drive bluez themselves | <https://mynixos.com/search?q=hardware.bluetooth.enable> |

### Networking and access

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `networking` | `networkmanager`, `resolved` | NetworkManager enablement, plus the DNS backend. `resolved` defaults to `networkmanager` and switches resolution to systemd-resolved instead of NetworkManager writing `/etc/resolv.conf` through openresolv (upstream's resolved module points NetworkManager at it and disables resolvconf on its own). Tailscale hosts need this: under openresolv tailscaled claims `resolv.conf` exclusively and forwards non-split queries to a snapshot of the real resolvers that nothing refreshes, so a link flap leaves every public lookup SERVFAILing until tailscaled restarts. `thkpd-pve1` opts out because its Pi-hole container publishes `0.0.0.0:53`, which collides with resolved's stub listener. | <https://mynixos.com/search?q=networking.networkmanager.enable>, <https://mynixos.com/search?q=services.resolved.enable> |
| `ssh` | `enable` | OpenSSH server with the fleet's authorized keys for root and the primary user; password auth and `PermitRootLogin = "prohibit-password"` are `mkDefault`, so hosts tighten them through `services.openssh.settings` | <https://mynixos.com/search?q=services.openssh.enable> |
| `tailscale` | `enable`, `acceptRoutes`, `acceptDns`, `extraUpFlags`, `secrets.authKey`, `authKeyFile` | client with both accept flags always passed to `tailscale up`; routing features default to `client` (`services.tailscale.useRoutingFeatures` overrides); `services.tailscale.serve` is used directly, and the module makes its unit wait for the backend | <https://mynixos.com/search?q=services.tailscale.enable> |
| `cloudflared` | `enable`, `secrets.token` (default `cloudflared-tunnel-token`), `tokenFile` (default null) | outbound-only Cloudflare Tunnel connector: a single hardened `cloudflared-tunnel` systemd service (`DynamicUser`, `ProtectSystem = "strict"`) runs `cloudflared tunnel run --token-file`, with the hostnames and origin rules living in the Zero Trust dashboard — so no inbound ports open and `Restart = "always"` rides out the edge drops on network flaps. Upstream's `services.cloudflared` only models legacy locally-managed tunnels, so this is native; the token (a name-style sops secret, or an explicit `tokenFile` bypass) authorises running the connector only — if leaked, refresh it in the dashboard and redeploy | <https://github.com/cloudflare/cloudflared> |
| `vpn.pia` | `enable`, `credentialsFile` | PIA/OpenVPN workflow; expects SOPS when credentials are secret-backed | <https://mynixos.com/search?q=services.openvpn.servers> |
| `kdeconnect` | `enable` | opens TCP+UDP 1714-1764 for KDE Connect. The daemon itself is a per-user thing and comes from the matching Home Manager module — see [HOME-MANAGER.md](HOME-MANAGER.md) | <https://mynixos.com/search?q=programs.kdeconnect.enable> |

### Packaging and applications

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `flatpak` | `enable`, `desktop`, `browsers`, `cad`, `gaming`, `extraPackages`, `unprivilegedRuntimeInstall` | wraps `nix-flatpak` with category toggles; every enabled category is concatenated with the host's `extraPackages` and deduped, so a host adds to the set rather than replacing it; `desktop` (Flatseal, LibreOffice, VLC, Moonlight, Warehouse) defaults to `packages.includeDesktop` and `gaming` (SGDBoop, Lutris) to `features.gaming.enable`, so either can be forced on or off per host; the root timer only updates the declared packages, so a desktop updater (KDE Discover) still handles the rest — `unprivilegedRuntimeInstall` adds a polkit rule granting `org.freedesktop.Flatpak.runtime-install` to active local sessions so a non-wheel user is not prompted for an admin password when an update pulls a new runtime branch | <https://mynixos.com/search?q=services.flatpak> |
| `cachix` | `enable` | turns on repo Cachix integration; asserts SOPS is enabled | <https://mynixos.com/search?q=nix.settings.substituters> |
| `onepassword` | `enable` | system-side 1Password integration | <https://mynixos.com/search?q=1password> |
| `vscode` | `enable` | system package integration for VS Code | <https://mynixos.com/search?q=vscode> |
| `helixnotes` | `enable`, `syncthing.{enable,path,id,label,devices}` | HelixNotes, a local Markdown notes app (Tauri; vaults are plain `.md` folders with app state in `.helixnotes/`). `syncthing.enable` declares the vault as a folder of the `syncthing` module, which it asserts is on, and applies upstream's ignore list from `stignore` beside the module — the per-device `state.json`, `sync_state.json`, `history/` and `trash/`, which conflict when synced. Shares are declared: `devices` must name entries of `services.syncthing.settings.devices`, because syncthing-init re-posts the folder on every start and would reset shares added in the web UI. App settings (`~/.config/helixnotes/`) are device-local and never synced | <https://helixnotes.com/docs>, <https://gitlab.com/ArkHost/HelixNotes> |

### Services and infrastructure

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `docker` | `enable`, `networks`, `containerBridges` | Docker engine plus optional named bridge networks; each network is created with a fixed bridge interface `br-<name>` (max 15 chars, asserted) so firewall rules can name a stable interface for container-to-host traffic; an already-existing network keeps its old bridge and must be recreated by hand to pick one up. A weekly `docker system prune --all` removes images, stopped containers, networks and build cache unused for 7 days (never volumes) | <https://mynixos.com/search?q=virtualisation.docker.enable> |
| `compose` | `projects.<name>` (`files`, `networks`, `envFile`, `prepare`, `runtimeDirectory`, `timeout`, `extraUpFlags`, `restartTriggers`, `snapshot.{dir,days}`) | shared scaffolding for compose projects as boot-time systemd oneshots — owns the unit ordering/lifecycle invariants and a `<name>-compose` day-2 wrapper; traefik, litellm, immich, odysseus, and paperclip declare their projects through it. With `snapshot.dir` set, a read-only btrfs snapshot of that directory is taken before every start (after `down`, so the data is quiescent) and kept `snapshot.days` days beside it in `<dir>.snapshots`: the manual rollback for an image bump whose migration went wrong (see [Immich](#immich-immich), "Rollback"); the directory has to be a subvolume (`v` tmpfiles rule), and elsewhere the step only logs. systemd owns project lifecycle end to end: containers carry `restart: "no"` so docker never restores a project at boot behind the unit's back (which would race `ExecStartPre` and start containers before secrets are staged), and `PartOf=docker.service` brings projects back with the daemon since `Requires=` propagates stop but not restart. With the NVIDIA container toolkit enabled, every project also orders after `nvidia-container-toolkit-cdi-generator.service`: a driver change restarts the generator but not docker, and a GPU project restarted in the same switch would otherwise fail with `unresolvable CDI devices` while the spec is rewritten. Units retry on failure (`on-failure`, 30s, bounded by a 5-in-600s start limit): a project that builds or pulls needs a registry, and no ordering edge expresses “the internet is up”. Trade-off of `restart: "no"`: nothing restarts a container that crashes while the unit sits `active` — docker's policy used to cover that, and now does not | <https://docs.docker.com/compose/> |
| `traefik` | `enable`, `dnsDomain`, `network`, `routes.<name>` (`host`, `port`, `url`, `auth`, `rateLimit`, `backend`, `extraHosts`, `network`), `claimedRoutes`, `dynamicFiles`, `secrets.*` | TLS-terminating reverse proxy as a compose project; declares its own sops secrets (name-style, `*File` escape hatches); the ACME account email is `personal-info/acme-email` in `secrets/secrets_common.yaml`, filled into `traefik.toml` as a sops template at activation, so it is in neither the repo nor the store; `routes` declares a routed service once and the module renders it as docker labels (`routeLabels`/`routeLabelFiles`) or a file-provider fragment (`backend = "host"` for a host port, `"url"` for a service on another machine), owning the entrypoint/cert-resolver/middleware-chain spelling; `dynamicFiles` stays as the escape hatch for routing `routes` cannot express; `backend` defaults to `"docker"`, whose labels reach traefik only if a module attaches them, so whichever module reads `routeLabels`/`routeLabelFiles` must also name the route in `claimedRoutes` — an unclaimed docker route is a build-time assertion rather than a route that silently never appears; the module opens the firewall port of every `backend = "host"` route on its network's bridge, since container-to-host traffic traverses INPUT | <https://doc.traefik.io/traefik/> |
| `attic` | `enable`, `port`, `apiEndpoint`, `storage`, `localPath`, `s3.endpoint`, `s3.bucket`, `s3.region`, `retentionPeriod`, `secrets.environment`, `environmentFile` | self-hosted Nix binary cache server (`services.atticd`, monolithic); chunks go to a local path — typically an NFS mount from TrueNAS, with atticd pinned to uid 568 (`apps`) for stable NFS ownership — or an S3 bucket; one sops env file carries the RS256 JWT secret (plus `AWS_*` keys for s3); pair with a traefik `routes` entry (`backend = "host"`, `auth = "none"`) for TLS | <https://docs.attic.rs/> |
| `immich` | `enable`, `version`, `publicHost`, `dataDir`, `libraries.<label>`, `transcoding`, `transcodingDevice`, `jobConcurrency.<queue>`, `machineLearning.{urls,ocr,local.device}`, `memory.server`, `tailnetService.enable`, `secrets.envSecret`, `mlServer.{enable,allowedClients}` | self-hosted photo/video library as a compose project (server + VectorChord Postgres + Valkey, optional local ML container) behind a traefik `routes` entry; `/data` is a NAS export, each user's originals are a separate mount bound at `/data/library/<label>` so the NAS can `mapall` writes to that user's uid, and Postgres/thumbnails/cache stay on local disk; system settings come from a native `immich-config.yaml` (the keys it sets are locked in the admin UI); `mlServer` is the standalone GPU role for a server elsewhere, with a `DOCKER-USER` client allowlist since the ML API has no auth; see [Immich](#immich-immich) below | <https://docs.immich.app/> |
| `frigate` | `enable`, `configFile`, `mediaDir`, `renderDevice`, `publicHost`, `network.{parent,subnet,gateway,address,macAddress}`, `coral.enable`, `secrets.{envSecret,sopsFile}` | NVR with object detection as a compose project whose only interface is a macvlan on the camera VLAN, so the router, not this host, decides who reaches it (traefik included, via a `url` route to the authenticated port 8971); `config.yml` is a host-local seed copied in once, then owned by Frigate; see [Frigate](#frigate-frigate) below | <https://docs.frigate.video/> |
| `localkit` | `enable`, `publicHost`, `network.{parent,subnet,gateway,address,macAddress}`, `secrets.{envSecret,sopsFile}` | A local stand-in for the PetKit cloud (device HTTP API, device MQTT broker, Garage S3 for camera uploads) that publishes the devices to Home Assistant over its existing broker; the app and broker share one macvlan address on the devices' VLAN, and the admin UI is a docker route on traefik's network; see [Localkit](#localkit-localkit) below | <https://localkit.io/> |
| `pinchflat` | `enable`, `publicHost`, `downloadsDir`, `secrets.{envSecret,sopsFile}` | Pinchflat-ngx (a maintained fork of Pinchflat) YouTube downloader as a compose project on traefik's network with no published port, so the `routes.pinchflat` docker route is the only way in; there is no login unless `secrets.envSecret` names a sops dotenv with `BASIC_AUTH_USERNAME`/`BASIC_AUTH_PASSWORD` (the app's only auth source: it has no UI for accounts), so leave it null only where everyone who can reach the hostname may control the app. The SQLite database stays on local disk in `/var/lib/pinchflat` (snapshotted before every start; upstream warns WAL is unreliable on NFS); downloads complete in the local `/var/cache/pinchflat` and move to `downloadsDir`, a NAS mount the unit requires, as a whole set. CalVer image tags, so the bump hint widens `pattern=` like paperclip's | <https://github.com/TheBadFella/Pinchflat-NGX/wiki> |
| `upsnap` | `enable`, `publicHost`, `port`, `scanRange`, `dns` | UpSnap Wake-on-LAN dashboard as a compose project on the host network (magic packets are LAN broadcasts), reached through a `backend = "host"` traefik route; the port is opened to docker's `br-*` bridges only, so traefik gets in and the LAN does not. UpSnap has its own login, so the route has no basic auth. PocketBase's SQLite stays in `/var/lib/upsnap`, snapshotted before every start | <https://github.com/seriousm4x/UpSnap> |
| `homarr` | `enable`, `publicHost`, `secrets.{envSecret,sopsFile}` | Homarr dashboard as a compose project on traefik's network (no published port), with the host docker socket mounted for its Docker integration. `secrets.envSecret` (default `homarr-env`) is a sops dotenv holding `SECRET_ENCRYPTION_KEY`, which encrypts the integration credentials in its database: losing it loses those credentials, not the boards. Its SQLite state is in `/var/lib/homarr`, snapshotted before every start | <https://homarr.dev/docs/> |
| `mealie` | `enable`, `publicHost`, `tailnetService.enable` | Mealie recipe manager as a compose project on traefik's network with no published port, so the `routes.mealie` docker route is the only way in; Mealie has its own login, so the route has no basic auth. `publicHost` is also its `BASE_URL` (links in notifications and invites), sign-up is off (users are invited from the admin UI), and the container runs under upstream's recommended 1000M memory limit. The SQLite database, images and Mealie's own backup zips stay on local disk in `/var/lib/mealie` (snapshotted before every start; upstream warns SQLite corrupts on network storage), owned by the image's uid 911, which the entrypoint chowns it to on every start. No SMTP, so password resets are done by an admin. `tailnetService.enable` publishes it as the Tailscale Service `svc:mealie` at `https://mealie.<tailnet>.ts.net` the same way as [Immich's tailnet access](#immich-immich) (same outside-the-repo steps), through the same rate-limited no-auth chain as the public route; `BASE_URL` stays `publicHost`, so invite links point there | <https://docs.mealie.io/> |
| `forgejo` | `enable`, `publicHost`, `sshPort`, `registration` | Forgejo git forge (SQLite, package/container registry) plus an Actions runner as one compose project. The web UI and registry go through a traefik route with no basic auth or rate limit (git clients and registry pushes carry their own auth and arrive in bursts); git over SSH is published on `sshPort`. The runner uses the host docker socket, reads its config from the module's native `runner.yml`, and keeps its registration (`.runner`) in `/var/lib/forgejo/runner`; it waits for Forgejo's healthcheck, since it exits on its first failed call and nothing restarts it. Registering a runner is manual (`forgejo-runner register` inside the container) | <https://forgejo.org/docs/latest/admin/> |
| `zigbee2mqtt` | `enable`, `publicHost`, `adapter`, `frontendPort` | Zigbee2MQTT as a compose project with the coordinator passed in by its `/dev/serial/by-id` path. `configuration.yaml` (MQTT credentials, network key) stays in `/var/lib/zigbee2mqtt` rather than the repo, because zigbee2mqtt rewrites it itself. The frontend has no login unless `frontend.auth_token` is set there, and it is published on `frontendPort` as well as routed | <https://www.zigbee2mqtt.io/guide/configuration/> |
| `pihole` | `enable`, `publicHost`, `extraHosts`, `webPort` | Pi-hole v6 as a compose project publishing `:53` (an assertion requires `systemd-resolved` off) and the admin UI on `webPort` and a traefik route. Its settings live in `etc-pihole/pihole.toml` under `/var/lib/pihole`, edited from the admin UI and snapshotted before every start; the v5 environment variables are not used. CalVer image tags, so the bump hint widens `pattern=` | <https://docs.pi-hole.net/docker/> |
| `syncthing` | `enable`, `guiAddress` (default `127.0.0.1:8384`), `openGuiFirewall` (default `false`), `secrets.{guiUser,guiPassword}`, `guiUserFile`, `guiPasswordFile` | P2P file synchronisation as the upstream `services.syncthing` system service, running as the primary user and opening the default transfer (TCP/UDP 22000) and local-discovery (UDP 21027) ports; devices and folders are managed from the web UI (`overrideDevices`/`overrideFolders` off). `guiAddress` binds the web UI — bind `0.0.0.0` and set `openGuiFirewall` (plus GUI credentials) to reach it over the LAN or Tailscale, since it is otherwise an unauthenticated admin surface. GUI login comes from sops (`secrets.guiUser`/`secrets.guiPassword`, or the `*File` escape hatches) and is applied over the REST API at boot so the credentials never enter the store | <https://mynixos.com/search?q=services.syncthing.enable> |
| `github-runner` | `enable`, `url`, `count`, `extraPackages`, `extraGroups`, `secrets.token`, `tokenFile` | native self-hosted GitHub Actions runner (`services.github-runners`); jobs share the host's `/nix/store` and nix-daemon, so there is no per-job disk budget; always ephemeral since the repo is public — pair with "Require approval for all outside collaborators"; ephemeral runners are exempt from restart-on-switch (`restartIfChanged = false`), since a switch would cancel the job in flight — each picks up a changed unit, including a new `extraPackages` PATH, when its current job ends | <https://mynixos.com/search?q=services.github-runners> |
| `deptui-agent` | `enable`, `watches.<name>` (`repo`, `branch`/`tag`, `interval`/`cron`, `hosts.<node>` flag sets), `listen.enable`, `gitCryptKeyFile`, `secrets.{listenToken,gitCryptKey}` | unattended deploy-rs runner (wraps `inputs.deptui.nixosModules.deptui-agent`); polls watched repos with `git ls-remote` and deploys from a private clone; runs as its own system user whose self-generated ssh public key sits in `ssh.authorizedKeys`; a watch that sets `git_crypt_key_file = gitCryptKeyFile` gets the base64 `secrets.gitCryptKey` sops secret decoded there at activation; the optional TCP listener exposes only bearer-token-gated kick/status for CI; control socket is group-gated — the primary user is in the group, so `deptui-agent status`/`kick` work without sudo; the listener binds `0.0.0.0:7337` and is opened with `services.deptui-agent.openFirewall` | <https://github.com/jdguillot/deptui> |
| `sops` | `enable` (default on), `deployUserAgeKey` | wraps `sops-nix` over `secrets/secrets.yaml`, decrypting with the host SSH key; can derive a user age key from it | <https://github.com/Mic92/sops-nix> |
| `proxmox` | `enable`, `ipAddress` | Proxmox VE via `proxmox-nixos`, plus the wiring a stock Debian node gets from its postinst and a NixOS node does not: root's `known_hosts` linked at the cluster file, and a boot-time oneshot that publishes this node's host keys into it under both hostname and IP; see [Proxmox](#proxmox-proxmox) below | <https://github.com/SaumonNet/proxmox-nixos> |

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
| `/data` | `dataDir` (NAS export) | staging, profile pictures, DB dumps, the `library/` root, `encoded-video/` (transcodes grow with the library; on a 200G root they filled the disk) |
| `/data/library/<label>` | `libraries.<label>` (one NAS export per user) | that user's originals, on their own export |
| `/data/thumbs` | `/var/lib/immich` (local disk) | regenerable, latency-sensitive |
| `/cache` | `/var/lib/immich/cache` (local disk) | data the server re-downloads (reverse geocoding); upstream wants it on fast local storage |
| Postgres data | `/var/lib/immich/postgres` (local disk) | upstream does not support Postgres on NFS; the Postgres 19 cluster lives in its `19/` subfolder |
| Job queue (Valkey) | `/var/lib/immich/redis` (local disk) | pending jobs survive a container recreate; upstream's compose has no volume here and loses the queue on every `down`/deploy |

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
  file, `{{y}}/{{y}}-{{MM}}/{{filename}}`). Change it later only together
  with the "Storage Template Migration" job.
- Immich owns the files it writes: a delete in Immich deletes on the NAS
  once the trash window (30 days) passes, and deleting a user deletes that
  user's folder contents.
- Immich never scans `library/` for files it did not write, so a staging
  folder such as `library/<label>/_import/` is invisible to it.

**First run.** Log in, create the admin (you), create the other users, set
storage labels, enable partner sharing between them. Settings are layered
(defaults, then UI-saved values, then the config file): every key
`modules/features/immich/immich-config.yaml` sets is locked in the admin UI,
and the rest stay editable there and persist in the database.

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
order; the local container is appended last as the fallback, capped at 3g,
with models unloading after 300 seconds idle. A GPU host runs the standalone
role (CUDA image, port 3003): `immich.mlServer.enable` with `allowedClients`
set to the server's IP. Published container ports bypass the NixOS INPUT chain, so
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
v4 with those notes and a before-deploying note in the pull request
(`docs/CI.md`, "Container images"), and moves the Postgres image tag with
it when upstream's own compose file does, because the server refuses an
extension version outside its range and updates the extension one way.

A Postgres *major* move is a hand edit: start once on upstream's `-upgrade`
variant of the new tag (it ships the old servers, runs `pg_upgrade` into
`postgres/<major>/` and keeps the old cluster as `postgres/<old>.bak`), then
switch to the plain tag, which refuses an older cluster. Delete the `.bak`
folder once the new release has run cleanly for a while.

**Rollback.** The compose unit snapshots `/var/lib/immich` read-only before every
start, after the previous `down`, into `/var/lib/immich.snapshots/<timestamp>`
(kept 14 days). When a bump goes wrong:

```bash
sudo systemctl stop immich
sudo mv /var/lib/immich /var/lib/immich.failed
sudo btrfs subvolume snapshot /var/lib/immich.snapshots/<timestamp> /var/lib/immich
# then put the old image back: revert the bump commit and deploy, which starts the unit
```

Reverting in git is the durable half; the deploy agent would otherwise
redeploy the new tag on its next poll. `/var/lib/immich` has to be a btrfs
subvolume for any of this: the tmpfiles rule creates one on a fresh host,
and an existing directory is converted once, with the unit stopped, by
moving it aside, creating the subvolume, and moving the contents back.

**Recovery.** `/var/lib/immich/postgres` is the only state a rebuild cannot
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
kept in the host's folder) is copied to `/var/lib/frigate/config/config.yml` by the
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
unit snapshots `/var/lib/frigate` (the SQLite DB and the live config) before every
start, and the rollback is the same as Immich's above with `frigate` in
place of `immich`.

Storage: `/var/lib/frigate` is local disk (SQLite on NFS risks corruption);
`mediaDir` is the NAS mount for recordings, ordered with
`RequiresMountsFor` so a missing mount fails the unit instead of filling
the root filesystem. `renderDevice` is renamed to `/dev/dri/renderD128`
inside the container for VAAPI and the OpenVINO detector; on a host with
two GPUs give the `/dev/dri/by-path/` name, since renderD numbers follow
probe order. `coral.enable` binds the whole `/dev/bus/usb` live (the Coral
re-enumerates with a new device number after its firmware loads) and adds
the host udev rules.

#### Localkit (`localkit`)

Local control for PetKit devices: Localkit answers the devices in place of
PetKit's cloud, and Home Assistant sees them through MQTT discovery on the
broker it already runs. Three choices shape the module.

**One address, two servers.** A converted device makes plain HTTP calls to
the API on port 80 and opens MQTT over TLS on port 443, both on fixed ports
at whatever its DNS overrides return. The `broker` service shares the app's
network namespace (`network_mode: service:localkit`), and the app runs with
`SSL_MODE=off` so its web server leaves 443 to the broker. So both answer
on `network.address`, and both overrides point there.

**Macvlan on the devices' VLAN, egress through its gateway.** As with
Frigate, the container's device-facing interface is a macvlan, so the
router's rules decide who reaches it, and `gw_priority` makes its default
route the VLAN's gateway: reaching Home Assistant's broker needs a router
rule from `network.address`, not a path through this host. Unlike Frigate's
camera VLAN, the host has its own address on this VLAN, and a host cannot
reach its own macvlan children, so traefik reaches the admin UI over the
shared docker network (a `docker` route) instead of a `url` route. Garage
sits on an internal network with no published ports.

**A fork's moving tag.** The app image is
`ghcr.io/jdguillot/localkit:local`, a fork's integration branch rebuilt by
its CI on every push, so the weekly bump reports it as floating and leaves
it alone; `localkit-compose pull` takes the newest build. The broker only
publishes a moving `main` tag. Garage is pinned and moves along v2.

Secrets are one sops dotenv under `secrets.envSecret`: the Home Assistant
broker's host, port and credentials, Garage's RPC secret and the S3 key pair
it creates on first start (`--default-bucket`), and optionally the camera's
RTSP credentials. The app generates its own `APP_KEY` on first boot into the
database directory. `/var/lib/localkit` (the SQLite DB, uploads, logs and
Garage's data) is local disk, snapshotted before every start.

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
regex wildcards), waits up to 180 seconds for pmxcfs to mount
and the node to become quorate, and exits 0 rather than failing a boot that
never reaches quorum.

**Bringing a new NixOS node into an existing cluster.** The module covers the
host-key side; these steps stay manual:

1. Add the host to `hosts/default.nix` and set `cyberfighter.features.proxmox`
   (`enable`, `ipAddress`) plus `users.users.root.openssh.authorizedKeys.keys`
   with the other nodes' root keys.
2. Deploy, then fill in `system.hostKey` from the generated
   `/etc/ssh/ssh_host_ed25519_key.pub` — chicken-and-egg, the key has to exist
   first. `modules/core/known-hosts` then pins it fleet-wide.
3. Add this node's root key to the other hosts' root authorized keys.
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
them.** Agents (Hermes natively, `ai.odysseus` from a container) point their
`base_url` at one shared server. Letting each agent bring its own runtime means
N copies of the weights resident on one GPU.

| Module | Main options | Notes | Upstream refs |
| --- | --- | --- | --- |
| `ai.ollama` | `enable`, `models`, `contextLength`, `port`, `exposeToContainers` | local OpenAI-compatible inference server at `/v1` | <https://mynixos.com/search?q=services.ollama> |
| `ai.litellm` | `enable`, `configFile`, `publicHost`, `secrets.envSecret` (default `litellm-env`), `secrets.sopsFile` | a LiteLLM proxy in front of `ai.ollama` — per-user API keys, routing and spend accounting over one shared server, so the team catalog is a native `litellm-config.yaml` (`configFile`, deployed verbatim) and clients address `https://<publicHost>/v1`. Runs as a compose project (gateway + Postgres for keys/spend) behind a traefik `routes` entry it declares itself; the DB salt key is set once and must never rotate. The `litellm-keys` host wrapper mints/updates/blocks keys (generate with `openssl rand -hex 32` for the `LITELLM_MASTER_KEY`/`LITELLM_SALT_KEY` in `secrets.envSecret`) | <https://docs.litellm.ai/docs/proxy/configs> |
| `ai.paperclip` | `enable`, `publicHost`, `disableSignUp`, `secrets.envSecret`, `secrets.sopsFile` | agent org chart, tickets, budgets and review stages; compose project behind traefik; Claude via a subscription sign-in or a per-agent LiteLLM key | <https://docs.paperclip.ing> |
| `ai.odysseus` | `enable`, `allowedOrigins`, `bundledSearxng`, `extraEnv`, `secrets.envSecret`, `secrets.sopsFile` | self-hosted AI workspace; a systemd oneshot drives `docker compose` off a pinned source tree | <https://github.com/odysseus-dev/odysseus> |
| `searxng` | `enable`, `port`, `baseUrl`, `openFirewall`, `exposeToContainers`, `secretKeyFile` | host-native metasearch (lives outside `ai.*` -- the AI stack is just one client), usable on its own and as the search backend for `ai.odysseus` | <https://mynixos.com/search?q=services.searx> |

#### Local inference (`ai.ollama`)

The module runs the `ollama-cuda` package variant and stores weights in
`/var/lib/models`. The CUDA variant is **not** in `cache.nixos.org` -- CUDA
is unfree, so Hydra never builds it. `cyberfighter.nix` ships `cache.nixos-cuda.org` for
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
KV cache  = 6-10GB at 64-128K context         halved by the q8_0 KV cache type
            scales with parallel slots (fixed at 1)
desktop   = 1-2GB if a compositor shares the GPU
```

Agentic workloads are context-hungry, so a lower quantisation at high context
generally beats a higher one at low context. Pin exact tags in `models` --
a floating tag like `:30b` can change quantisation upstream and move the budget
out from under you.

Two models stay resident at once (`OLLAMA_MAX_LOADED_MODELS = 2`): an agent
that uses a small auxiliary model for side tasks (compression, title
generation, tool-call judging) would otherwise evict the primary on every
side call and pay a multi-gigabyte reload.

An idle model is unloaded after 30 minutes (`OLLAMA_KEEP_ALIVE`), trading
warm-start latency against handing the card back. `"-1"` pins forever, which
is right for a headless box and wrong for one that also games.

These, flash attention and the KV cache type are fixed in the module; context
length is the per-host knob (`contextLength`). Anything else goes through
`services.ollama.environmentVariables`.

#### Hugging Face models

Any GGUF repo on the Hub can be pulled directly, no Modelfile needed:

```bash
ollama pull hf.co/{user}/{repo}:{QUANT}     # huggingface.co also works
```

GGUF repos only -- a safetensors repo will not work. Omitting the quant tag
gets `Q4_K_M` when the repo has it, otherwise whatever Ollama considers
reasonable; always name it explicitly when VRAM is tight. Quant tags are
case-insensitive and the full `.gguf` filename works as a tag too.

Models pulled by hand persist: the loader unit only ever runs `ollama pull`
on the declared list and never reconciles. Pull ad hoc to evaluate, then paste
the exact `ollama list` name into `models` for reproducibility.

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

#### Pointing Hermes at a local model

Hermes runs per user, through the Home Manager module
(`cyberfighter.features.hermes`, see [HOME-MANAGER](HOME-MANAGER.md)).
Upstream's CLI attaches to the gateway's socket and refuses
(`unsafe_control_path`) unless the caller's uid owns `HERMES_HOME`, so a
system gateway under its own user cannot back a person's interactive use.
Its `config.yaml` is the host's own file
(`hosts/ryzn-server/hermes-config.yaml`).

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

#### Publishing the Hermes webapp

The gateway's browser dashboard is published through a `backend = "host"`
traefik route (`hermes.cyberfighter.space` -> `host.docker.internal:9120`)
with no traefik middleware: the webapp serves its own sign-in gate, so the
route stays `auth = "none"`. Three pieces have to line up for the route to
work, and each fails quietly on its own:

- The host's `hermes-config.yaml` sets `webapp.enabled`, `host: "0.0.0.0"`
  and `port: 9120`. Left unset, the webapp binds an ephemeral **loopback**
  port instead, which no container can reach.
- The sign-in credentials live in the sops `hermes-env` dotenv as
  `HERMES_DASHBOARD_BASIC_AUTH_USERNAME` / `_PASSWORD`, plus
  `HERMES_DASHBOARD_BASIC_AUTH_SECRET` so the session key survives a restart
  (without it every restart logs everyone out). They are never in
  `hermes-config.yaml`, which is world-readable store.
- The firewall: hermes is a Home Manager service, so it cannot open its own
  port. The traefik module opens the port of every `backend = "host"` route
  on its network's bridge (`br-web` here), because container-to-host traffic
  traverses INPUT and docker's DNAT only covers the published 80/443. The
  bridge name is stable because `cyberfighter.features.docker.networks` pins
  it (`br-web`); a network created before that change keeps Docker's random
  `br-<hash>` name and must be recreated by hand.

The webapp engages its auth gate for any non-loopback bind, and validates
the `Host` header against `webapp.public_url`, so both must name the real
public hostname.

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

**The JSON format is the setting that matters**, so the module always serves
`formats: [html, json]`. Upstream serves `[html]` only, and every
programmatic client needs `json`. Get it wrong and the failure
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

The limiter (rate limiting and bot detection, which pulls in a local Redis) is
off. It exists to keep scrapers off a *public* instance and cannot tell them
apart from your own API clients, so turning it on without adding those clients
to its pass list is the normal way JSON search starts returning 429 to
Odysseus.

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
tree is the supported install. The module pins that tree as the tack pin
`odysseus` (upstream's `dev` branch, where fixes land first) and a systemd
oneshot runs `docker compose up -d --build`, so a bad upstream commit can
never block a `nixos-rebuild`, and the pinned rev is the only version pin. `tack update odysseus` bumps it.

Two details the compose invocation depends on:

- **`-p odysseus`.** The project directory is a store path, so without an
  explicit project name every source bump renames the project and orphans its
  named volumes (`odysseus_chromadb-data`, `odysseus_searxng-data`).
- **The bridge name.** Compose would name its bridge `br-<random>`, and the
  firewall hole `ai.ollama` opens is per-interface. `host-gateway` resolves to
  `docker0`'s address, but the packet still *arrives* on the compose bridge, so
  `exposeToContainers`' `docker0` rule never matches it. The module pins the
  interface name (`br-odysseus`) and opens `ai.ollama.port` on it.

`OLLAMA_BASE_URL` is `http://host.docker.internal:<port>/v1` whenever
`ai.ollama` is enabled with `exposeToContainers`. The `/v1` suffix is required;
the bare root 404s.

**Environment reaches the container through the override, not `--env-file`.**
Compose's `--env-file` only feeds *interpolation*: a key that upstream's
`environment:` block does not already list stops at compose and never reaches
the process. The generated override re-declares every non-compose key for that
reason -- without it, `extraEnv` would silently do nothing.

##### Patches

The module applies its `patches/` to the pinned source before the image is
built, via `applyPatches`, so dropping one when it lands upstream is a
one-line change rather than a re-pin.
Each file carries its upstream issue in a header comment.

The first fixes **deep research against a local model**. Upstream probes
the endpoint before starting research (`src/research_handler.py`, a `"hi"` with
`max_tokens=5`) using a hardcoded `timeout=15, max_retries=1`. A cold model load
loses that race, so research fails outright unless an earlier chat happened to
warm the model -- measured here, a cold `qwen3-coder:30b-a3b-q4_K_M` takes
**~40s** to page into VRAM, against a 15s budget. Chat has no such probe, which
is exactly why "say hello first, then research" works.

That is upstream [#4620](https://github.com/odysseus-dev/odysseus/issues/4620),
still open; PR #4628 proposed this same fix and was closed unmerged. The patch
makes the value read `ODYSSEUS_RESEARCH_PROBE_TIMEOUT`, which
the module sets to 180. Size it against a *cold* load, not a warm one.

A related trap when debugging this: `DEAD_HOST_COOLDOWN = 20.0` in
`src/llm_core.py` marks a host dead after a connect failure and fast-fails
everything to it for 20s, so an immediate retry also goes nowhere.

##### Dropping the bundled SearXNG

`bundledSearxng = false` removes the SearXNG container from the compose project
and points `SEARXNG_INSTANCE` at `searxng` on the host. ChromaDB and ntfy are
untouched.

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

Ports: the UI on `127.0.0.1:7000`, and loopback-only `8100` (ChromaDB), `8080`
(SearXNG, when bundled) and `8091` (ntfy). Docker publishes these with its
own DNAT rules, which never traverse the INPUT chain `networking.firewall`
manages -- the loopback bind and the app's own login are the whole
access-control story.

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
publishes `127.0.0.1:<port>` for host-local clients.
Telemetry (`PAPERCLIP_TELEMETRY_DISABLED`, `DO_NOT_TRACK`), the announcements
feed and Claude Code's non-essential traffic are switched off in the compose
file, and `PAPERCLIP_SECRETS_STRICT_MODE` forces agent API keys to be secret
references rather than inline values.

State is `/var/lib/paperclip`: `postgres/` and `data/`
(`PAPERCLIP_HOME`, holding the secrets master key, uploads and agent
workspaces). Paperclip's encrypted secrets restore only with both the
database and that key, so one `snapshot.dir` covers the pair.

The image tag is CalVer (`2026.1012.0`). The weekly bump's derived pattern
freezes the first number, which here is the year, so the `# bump:` comment
widens it to `^[0-9]+\.[0-9]+\.[0-9]+$` (stable tags, no `-cloud`).

##### Local models for OpenCode agents

Paperclip `2026.1012.0` has no custom-gateway AI connection (it validates API
keys against fixed provider endpoints), so the module registers LiteLLM as an
OpenCode provider in the server env instead: `PAPERCLIP_OPENCODE_PROVIDERS`
names a `litellm` provider at `http://litellm:4000/v1`, keyed by
`PAPERCLIP_LITELLM_KEY` from `paperclip-env`. The opencode_local adapter
falls back to the server env when an agent sets none, so every OpenCode agent
-- including workers the CEO hires, which cannot be given arbitrary env --
selects `litellm/team-coder` with no per-agent setup.
`PAPERCLIP_OPENCODE_SMALL_MODEL` pins OpenCode's helper model to `team-coder`.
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
sudo litellm-keys generate paperclip-local --models team-coder
```

##### Intended org chart

- **CEO:** `claude_local` on a Claude connection signed in during onboarding.
  It plans, hires and delegates; enable board approval for hires so it cannot
  bind a company secret to a new agent unreviewed.
- **Workers:** `opencode_local` on `litellm/team-coder` (see "Local models for OpenCode agents").
- **Credentialed workers:** each gets only the secrets you bind to it -- the
  CEO cannot bind arbitrary secrets on hires. Git access, for example, is a
  Forgejo bot-account token as a Paperclip secret plus `GIT_CONFIG_*` env
  that turns it into a credential helper, so nothing lands on disk.
  Hermes is not a worker: it runs as the user.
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
| `gaming` | `enable` | desktop gaming stack: Steam (Remote Play and local-transfer ports open, gamescope session), GameMode, MangoHud, ProtonUp and Ludusavi | <https://mynixos.com/search?q=programs.steam.enable> |
| `sunshine` | `enable`, `encoder`, `csrfAllowedOrigins`, `keepDisplayOn`, `settings` | Sunshine game-stream host for Moonlight (wraps `services.sunshine`). Capture is KMS, which reads the DRM scanout framebuffer with no compositor consent dialog and can grab the lock screen — the right backend for a headless seat (a dummy plug); on an NVIDIA host the package is rebuilt with `cudaSupport` so `encoder` (default `nvenc`) is hardware-encode rather than software x264, which `keepDisplayOn` (default on) protects by stopping Plasma's power management from dropping the CRTC a KMS capture needs. `csrfAllowedOrigins` whitelists the `https://host:47990` web-UI origin so the panel is reachable beyond localhost; `settings` merges extra `sunshine.conf` keys (e.g. `back_button_timeout`) — the config is declarative, so changes made in the web UI do not persist. The user unit carries `ConditionUser` for the host's primary user: upstream wants it by `default.target`, so any other lingering user manager would otherwise start its own instance at boot and take the ports. Pairs with `gaming`'s `steam.gamescopeSession` on a Big Picture stream target | <https://github.com/LizardByte/Sunshine> |
| `gameserver` | `enable`, `ludusavi.enable`, `ludusavi.games`, `ludusavi.roots`, `ludusavi.customGames` | backup-aware game server plumbing | <https://mynixos.com/search?q=systemd.timers> |
| `gameserver.astroneer` | `enable`, `serverName`, `gamePort`, `openFirewall`, `publicIpFile`, `serverPasswordFile` | AstroTuxLauncher-based Astroneer server | <https://github.com/CreeperHost/AstroTuxLauncher> |
| `gameserver.playit` | `enable`, `package`, `secretPath` | Playit tunnel helper module; note that `vm-gameserver-nix` currently uses `services.playit` directly in the host config | <https://mynixos.com/search?q=playit> |

## Practical examples

### Desktop host

```nix
{
  cyberfighter = {
    # profile and identity default from the host's hosts/default.nix entry
    features = {
      desktop.environment = "plasma6";
      graphics.enable = true;
      docker.enable = true;
      tailscale.enable = true;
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
      ssh.enable = true;
      docker.enable = true;
      tailscale.enable = true;
    };
  };

  # Key-only authentication.
  services.openssh.settings = {
    PasswordAuthentication = false;
    PermitRootLogin = "no";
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
