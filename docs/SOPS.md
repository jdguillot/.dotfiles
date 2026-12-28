# SOPS guide

This repo uses `sops-nix` for both system-level and Home Manager secrets.

There are three main secret flows:

- system secrets for hosts, usually from `secrets/secrets.yaml`
- shared user secrets for Home Manager, from `secrets/secrets_common.yaml`
- encrypted SSH host snippets in `home/modules/features/ssh/ssh-hosts.yaml`

## Secret files used in this repo

| File | Purpose |
| --- | --- |
| `.sops.yaml` | recipient and creation-rule configuration |
| `secrets/secrets.yaml` | shared system/host secrets |
| `secrets/secrets_common.yaml` | shared Home Manager and identity secrets; personal info, no credentials (the traefik module also reads its ACME email from here) |
| `secrets/homarr.yaml` | `homarr-env` for thkpd-pve1's Homarr. A separate file because it was added from a machine that can encrypt to the `secrets/` recipients but not decrypt `secrets.yaml`; it can be folded in with the recovery key |
| `home/modules/features/ssh/ssh-hosts.yaml` | encrypted SSH host snippets for Home Manager |
| `hosts/work-nix-wsl/100-PKROOTCA290-CA.yaml` | host-local work CA secret used by `work-nix-wsl` |

Everything under `secrets/` is also git-crypt encrypted (`.gitattributes`),
so the public repo does not show even the sops key names. Hosts and CI
build from unlocked checkouts, so the decrypted files reach the store and
the LAN-only attic cache, but never the public cachix; see "git-crypt in
CI" in [CI.md](CI.md). Rotating the git-crypt key means updating the
`GIT_CRYPT_KEY` Actions secret and the deptui-agent `git-crypt-key` sops
secret with it.

## System-side SOPS module

The NixOS wrapper lives at `modules/features/sops/`.

Available options:

- `cyberfighter.features.sops.enable` (on by default)
- `cyberfighter.features.sops.deployUserAgeKey`

### What it does

When enabled, the module:

- points `sops.defaultSopsFile` at `secrets/secrets.yaml`
- uses the host SSH key (`/etc/ssh/ssh_host_ed25519_key`) as an `age` source via `sops.age.sshKeyPaths`
- stores the generated machine key at `/var/lib/sops-nix/key.txt`
- can derive a user-readable age key at `~/.config/sops/age/keys.txt` during activation when `deployUserAgeKey = true`

### Typical host usage

Nothing to set: every host gets it. A host whose primary user also needs to
decrypt adds the user key:

```nix
{
  cyberfighter.features.sops.deployUserAgeKey = true;
}
```

### Dotenv-style secrets (Hermes Agent)

Hermes (Home Manager `cyberfighter.features.hermes`, as on ryzn-server)
expects one SOPS key holding a whole dotenv blob rather than a single value,
because upstream merges the file into `$HERMES_HOME/.env`:

```yaml
# secrets/secrets.yaml
hermes-env: |
  ANTHROPIC_API_KEY=sk-ant-...
  OPENROUTER_API_KEY=sk-or-...
```

The host declares the secret: a host-key secret with `owner` set to the
user, passed to the module as `environmentFiles =
[ "/run/secrets/hermes-env" ]`. The user's age key stays off
`secrets/secrets.yaml`. Add or edit the blob with `sops secrets/secrets.yaml`;
the user gateway picks up a change at its next start.

### Dotenv blobs for the agent stack on ryzn-server

Compose projects take the same shape, staged into `/run/<project>/env` and
interpolated by compose. Generate values with `openssl rand -hex 32`.

```yaml
# secrets/secrets.yaml
paperclip-env: |
  POSTGRES_PASSWORD=...
  BETTER_AUTH_SECRET=...
  PAPERCLIP_TOOL_ACTION_SIGNING_SECRET=...
  PAPERCLIP_PUBLIC_HOST=<private hostname traefik routes>
  PAPERCLIP_LITELLM_KEY=<litellm-keys generate paperclip-local ...>
litellm-env: |
  # existing keys, plus the provider key for the claude-verify route
  ANTHROPIC_API_KEY=sk-ant-...
```

`PAPERCLIP_LITELLM_KEY` is the shared `paperclip-local` LiteLLM key every
OpenCode agent uses. Per-agent LiteLLM keys (a secret-bound Claude reviewer)
live in Paperclip's own encrypted secret store instead -- not in SOPS. See
[MODULES](MODULES.md#paperclip-aipaperclip).

### When to use `deployUserAgeKey`

Use `deployUserAgeKey = true` on hosts where the main user should be able to work with age-backed Home Manager or local SOPS workflows without manually copying a key out of the host.

Current examples in this repo include `sys-galp-nix` and `thkpd-pve1`.

## Home Manager SOPS module

The Home Manager wrapper lives at `home/modules/features/sops/`.

Available option:

- `cyberfighter.features.sops.enable`

### What it does

When enabled, it:

- uses `secrets/secrets_common.yaml`
- generates an age key at `~/.config/sops/age/keys.txt`
- exposes shared secrets such as:
  - `personal-info/fullname`
  - `personal-info/email`
  - `personal-info/github`
  - `personal-info/work-email`
  - `personal-info/work-github`

### Typical home usage

```nix
{
  cyberfighter.features.sops.enable = true;
}
```

Other modules can consume those shared secrets. In this repo, the `tools.jujutsu` submodule can use SOPS-backed identity values when `useSecretsForIdentity = true`.

## SSH host entries stored with SOPS

The Home Manager SSH module can read encrypted host entries from `home/modules/features/ssh/ssh-hosts.yaml`.

Relevant SSH options:

- `cyberfighter.features.ssh.enable` (on by default)
- `cyberfighter.features.ssh.onepass`
- `cyberfighter.features.ssh.hosts`

Example:

```nix
{
  cyberfighter.features.ssh = {
    onepass = true;
    hosts = [
      "thkpd-pve1"
      "simple-vm"
    ];
  };
}
```

The encrypted file is expected to store top-level aliases whose values are multiline SSH directives. Conceptually, entries look like this:

```yaml
my-server: |
  HostName 192.168.1.50
  User root
  IdentityFile ~/.ssh/id_ed25519
```

When `hosts` is non-empty and the encrypted file exists, the module:

- enables the Home Manager SOPS module by default
- decrypts the requested aliases
- renders an SSH include file from those aliases
- adds that include file to `~/.ssh/config`

## Adding a new host to secrets

The repo helper script is the fastest path:

```bash
./scripts/nixos-anywhere.sh \
  --hostname my-host \
  --target root@192.168.1.50 \
  --secrets \
  --ssh-host \
  --user cyberfighter
```

That flow is designed to help with:

- seeding or creating a host SSH key in 1Password
- converting the host public key into an age recipient
- updating `.sops.yaml`
- refreshing `secrets/secrets.yaml` and `secrets/secrets_common.yaml` via `sops updatekeys`
- adding the host alias to encrypted SSH host definitions
- adding that alias to one or more `home/<user>/home.nix` files

## Manual patterns

### Module secrets are name-style

`cyberfighter.*` modules that consume secrets take a secret *name* (with
a sensible default) and declare the `sops.secrets` entry themselves —
including `mode`, `owner`, and the `restartUnits` needed for a
secrets-only deploy to reach the service. Hosts only override the name
when it differs, and never re-declare the secret:

```nix
{
  cyberfighter.features.tailscale.secrets.authKey = "tailscale-authkey";
  cyberfighter.features.gameserver.astroneer.secrets.serverPassword =
    "astroneer-server-password";
}
```

Each of these modules keeps a `*File` escape hatch (`tokenFile`,
`authKeyFile`, …) taking an explicit path for non-sops sources; setting
it bypasses the module's sops declaration.

Note that sops-nix lays every secret out by name in one directory, so a
flat secret name and a nested one sharing its prefix collide (`truenas`
as a file vs `truenas/api-key`, which needs `truenas/` to be a directory).
This is why the `tools.mcp` module registers its TrueNAS secrets as
`mcp/truenas/*` rather than `truenas/*`: the SSH module's flat `truenas`
host secret would otherwise block them.

### Referencing a system secret directly

For upstream services with no `cyberfighter.*` module (e.g.
`services.playit`), the host declares the secret and passes the path:

```nix
{
  sops.secrets."my-secret" = { };

  systemd.services.my-service.serviceConfig.EnvironmentFile =
    config.sops.secrets."my-secret".path;
}
```

### Referencing a shared Home Manager secret

```nix
{
  cyberfighter.features.tools.jujutsu = {
    enable = true;
    useSecretsForIdentity = true;
  };
}
```

## Current repo usage

Current hosts use SOPS for things like:

- the shared host secrets file at `secrets/secrets.yaml`
- the work CA on `work-nix-wsl` via `hosts/work-nix-wsl/100-PKROOTCA290-CA.yaml`
- Playit and Astroneer secrets on `vm-gameserver-nix`
- shared personal identity values for Home Manager
- encrypted SSH host aliases consumed by the Home Manager SSH module
- dotenv blobs for compose projects (`litellm-env`, `immich-env`, `attic-env`, `paperclip-env`), staged into the unit's runtime directory and interpolated by compose

## If a secret reaches the public repo

Treat it as leaked the moment it is pushed. Public pushes are scanned by bots
within minutes, and a rewritten commit stays reachable by SHA on GitHub — and
in every clone and fork — until GitHub Support purges it. In order:

1. **Rotate or revoke the secret.** This is the fix; everything after it is
   cleanup. Put the new value in with `sops secrets/secrets.yaml` and deploy.
2. **Rewrite history without it** — `git filter-repo --invert-paths --path
   <file>`, or `--replace-text` for a value inside a tracked file — and
   force-push `main`.
3. **Prune the releases that pin the old history.** CI records a release per
   push, tagged with the commit's short SHA, and a force-push moves none of
   them: every one from the leak onward keeps serving the old tree through
   its "Source code" links.

   ```bash
   scripts/prune-orphan-releases.sh          # dry run: lists what would go
   scripts/prune-orphan-releases.sh --apply
   ```

   `latest` is reported but never deleted — `deptui-agent` watches it — and
   the force-push's own CI run moves it onto the new `main` once it builds.
   Deleting needs a `gh` account with push access to this repo; with several
   logged in, `gh auth status` shows which one is active.
4. **Ask GitHub Support to purge** cached views and dangling commits. They
   only act when rotation alone does not mitigate the risk.

GitHub secret-scanning push protection (repository Settings → Code security)
rejects a push containing a recognised credential before it lands, which is
far cheaper than all of the above.

## Troubleshooting

If a secret-backed setting is not appearing where expected, check:

- that the relevant module has `enable = true`
- that the host or user is present in the correct encrypted file's recipients
- that the referenced secret key exists
- that the consuming module points at `config.sops.secrets.<name>.path`
- that the machine has the expected age key available

For Home Manager SSH entries, also confirm that:

- the alias exists in `home/modules/features/ssh/ssh-hosts.yaml`
- the alias is listed in `cyberfighter.features.ssh.hosts`
- `cyberfighter.features.ssh.enable` has not been turned off

## Further reading

- `sops-nix`: <https://github.com/Mic92/sops-nix>
- `sops`: <https://github.com/getsops/sops>
- `age`: <https://age-encryption.org/>
