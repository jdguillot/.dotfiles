# CI

Everything here runs on the self-hosted runners on `ryzn-server`
(`cyberfighter.features.github-runner`, four ephemeral instances). That
choice is load-bearing rather than a cost saving: the jobs share the host's
`/nix/store` and nix-daemon, so a build is warm, its result is already on the
machine the others substitute from, and the cache push happens from the host
that just built it. `ubuntu-latest` would build a desktop closure from
scratch every time and then copy it somewhere else.

Because the repo is public, keep the runners ephemeral and keep "Require
approval for all outside collaborators" on in the repo's Actions settings.
That gate is the only thing between a fork PR editing a workflow and code
running on the server.

The runner's job PATH is nearly empty by design; anything a workflow calls
has to be listed in `github-runner.extraPackages` on `ryzn-server`. Today
that is `cachix`, `attic-client`, `findutils`, `git-crypt`, `gh`, `jq`,
`markdownlint-cli`, `tack`, `opencode`, `mcp-nixos`, `curl`, `gawk`,
`diffutils`, `util-linux` and `deptui-agent`.

Adding a tool there does nothing until `ryzn-server` is rebuilt, and even
then each runner takes the new PATH only after it next finishes a job. A
switch deliberately does not restart the ephemeral runners: stopping one
cancels the job it is running, and CI's deploy job waits through this very
host's switch. The failure a missing tool causes is opaque — `jq: command not found` partway through
some script, with nothing connecting it to a pending `nixos-rebuild`. The
bump workflow's jobs therefore open with
`.github/scripts/preflight.sh <tools…>`, which names what is missing and
what to run:

```bash
deploy .#ryzn-server.system --remote-build
```

Preflight also fails when the store's or the workspace's filesystem has
less than `PREFLIGHT_MIN_FREE_GB` (default 15) GiB free. A job that runs
the disk out mid-build crashes the runner worker: GitHub gets no job log,
and none of the failure-path steps run. Failing early keeps the log and
names the full mount. During builds, ryzn-server's `nix.settings.min-free`
/ `max-free` (20G / 60G) make the daemon collect dead store paths. Neither
can free space held by something outside the store, such as game installs
in `/home`.

### `hashFiles()` is unavailable

Do not use the `hashFiles()` expression function in these workflows. The
runner evaluates it by shelling out to its own bundled Node, and
`NodeUtil.GetInternalNodeVersion()` in actions/runner 2.337.0 can only ever
return `node20` — the forced-version environment variable is validated
against a list holding just that. Nixpkgs links only `externals/node24`,
having dropped node20 when it reached EOL, so the process never starts.

The failure is worth recognising because of how it lands: a template
expression that throws is a *job* failure, not a step failure, so
`continue-on-error: true` does not contain it and every later step is
skipped. The annotation reads `The template is not valid` and names a
working directory that does exist, which points away from the real cause.

Test for a file with `[ -s <file> ]` inside the step's `run:` instead, and
move the rest of the condition into `if:`. Where a real content hash is
needed, `sha256sum` is on the PATH via `coreutils`.

## `ci.yml` — build, cache, release, deploy

Triggered by pushes to `main`, by pull requests, and weekly on Sundays.

```
               ┌─> build (matrix, one per host) ─┬─> deploy-checks ─┐
list-hosts ────┤                                 ├─> flake-check ───┼─> record ──> deploy
               └─> home  (matrix, one per home) ─┴─> push ──────────┘

formatting  (independent; gates nothing)
```

- **list-hosts** emits the host and home lists, read straight out of the
  flake. A host added to `hosts/default.nix` joins the build matrix with no
  workflow edit. Evaluation only, deliberately: see **flake-check** below.
- **build** builds each host's `system.build.toplevel`. `fail-fast: false`,
  so one broken host does not cancel the others, and each successful build
  uploads its toplevel store path as a `path-<host>` artifact.
- **home** builds each `homeConfigurations.<user>@<host>.activationPackage`,
  the standalone `home-manager switch` targets. Nothing else in CI touches
  them — the host matrix builds `nixosConfigurations`, and the flake check
  only evaluates them — so this is the one part of the check that was not
  already redundant, and it runs in parallel instead of serially inside the
  gate. Their closures reach the caches too, so `hs` on the other machines
  pulls instead of building. The attribute name carries an `@`, so the
  attrpath needs quoting inside the flake reference.
- **flake-check** runs `nix flake check --no-build --show-trace`, *after* the
  matrix rather than ahead of it. Evaluating a flake output can need a store
  path realised — hermes-agent is uv2nix, import-from-derivation throughout —
  and `--no-build` refuses to realise it, so a check run first fails on a cold
  store with `path '...' is not valid`, naming something unrelated to the
  change. By the time the matrix is done the store holds everything. Same
  reasoning, and the same fix, as `check-and-build.sh`.
- **formatting** builds `checks.x86_64-linux.formatting`, which runs the
  flake's `formatter` (treefmt with nixfmt, `secrets/` and `.tack/`
  excluded) in `--ci` mode over the tracked tree. It needs nothing else
  and nothing needs it: `record` does not wait on it, so a formatting slip
  marks the run red without holding back a deploy. Fix with `nix fmt`.
- **deploy-checks** builds `checks.x86_64-linux.{deploy-schema,deploy-activate}`
  once the matrix has the toplevels those depend on. It runs only when every
  host built; a missing toplevel would fail the activation check for a reason
  that has nothing to do with the deploy config.
- **push** calls the reusable `push-cache.yml` with whatever artifacts exist.
  Hosts that failed simply have no artifact, so a partial run pushes the
  hosts that worked and names the ones it skipped in the job summary.
- **record** does two things for the commit. It force-moves the `latest`
  tag, and it records the commit itself: an immutable new release and
  lightweight tag named after the commit's short SHA, created once, never
  touched again, and given GitHub's Latest badge, so the Releases page grows
  by one entry per push to `main` and history is browsable instead of being
  overwritten. There is deliberately no `latest` *release*: an edited
  release keeps its first publish date, so a moving one read "released 4
  days ago" on every run while its notes were current. After a history
  rewrite these per-commit tags still pin the old commits — see "If a secret
  reaches the public repo" in `docs/SOPS.md`. Pushes to
  `main` only, and only once **flake-check**, **deploy-checks** and
  **push** all succeeded — a plain `needs` already skips the job when any of
  them failed or was skipped. The tag is the ref `deptui-agent` watches
  (see `docs/DEPLOYMENT.md`), which is why it may only ever point at a tree
  that built, checked and reached the caches: a host switching to an
  uncached closure would rebuild it locally. The ref is force-moved rather
  than deleted and recreated because the agent resolves it with
  `git ls-remote`, and a poll landing in the gap would find nothing. A tag
  push matches no `branches` filter, so it does not re-trigger the workflow.
- **deploy** runs `deptui-agent kick --watch fleet` then `--watch self`
  over the agent's control socket — the runners are the agent's host, so
  the TCP listener and its token are not involved. The CLI is on the job
  PATH from `github-runner.extraPackages`, and socket access comes from
  `github-runner.extraGroups` putting the runner units in the agent's
  group. A kick is "check now" and names no ref. Kicks that land mid-run
  are queued, so `fleet` runs first and the self-deploy of `ryzn-server`,
  which restarts the agent, waits for it.

  It then runs `.github/scripts/verify-deploy.sh`, which reports whether the
  commit actually reached each host. The agent already knows —
  `deptui-agent status --json` carries the revision each host last deployed —
  so this reads the same socket the kick used and needs no ssh to the fleet
  and no secret. A kick only queues a poll, so the script cannot watch for a
  run to start and end without racing it; it waits on per-host state instead,
  treating a host as settled once it has deployed the revision or reached a
  state that will not change on its own (failed or held at this revision,
  paused, offline). The result is a table in the job summary.

  When the revision changes the agent's own package, the self-deploy
  restarts it and its socket is briefly gone. Before the kick,
  `.github/scripts/agent-update.sh` compares the store path in the running
  agent's `ExecStart` with the package this checkout evaluates to for the
  runner's host, and sets `AGENT_UPDATE` for the job; with it set, the
  verify step keeps polling through an unanswered socket until its timeout
  instead of failing. Without it, an agent that does not answer fails the
  job at once.

  A host whose deploy **failed** fails the job with an `::error::`. The
  agent records `failed` only when the deploy itself broke, and a failure
  during activation means deploy-rs rolled the host back: the tree built, but
  it does not run there, which is a broken deploy and not something to scroll
  past on a green run. A held, paused or offline host, or one the agent had
  not reached before the timeout, is a `::warning::` instead — nothing broke,
  and an approval or the next kick clears it.

### Why the gate keeps `--no-build`

This was tried the other way and measured, so it is worth writing down.

`nix flake check` type-checks every output, collects the derivations among
them — from `checks`, `packages`, `apps`, `devShells`, `hydraJobs` — and
realises that set at the end. `--no-build` skips exactly that last step.
`nixosConfigurations` are *not* in the set: their `system.build.toplevel` is
forced but never queued, which you can see in the check's own output, where
each collected derivation gets a `derivation evaluated to /nix/store/…drv`
line and the NixOS configurations get none.

That makes it tempting to drop the flag, since this flake's whole build set
is two small deploy-rs derivations. It is a trap. `deploy-activate` depends
on each node's profile path, and realising a derivation realises its inputs,
so building it builds every host toplevel — serially, inside the gate,
before the matrix starts. Measured on these runners: **54s with the flag,
7m22s without**, after which every matrix job was a cache hit because that
one job had already done their work.

So the checks are built in their own job after the matrix, where the
toplevels already exist and they cost what they should.

Nor does any of this bear on the intermittent `error: path '...-source' is
not valid`, which is an *evaluation*-time failure: `nix-gc` deletes a flake
input's source while the fetcher cache
(`~/.cache/nix/fetcher-cache-v*.sqlite`) still records it as present, so the
next eval is handed a dead store path and the one after it re-fetches. It has
been seen on both the laptop and the runner. Re-running is the fix.

Two gates are worth understanding:

- The push job requires `needs.list-hosts.result == 'success'`. A skipped
  `needs` still satisfies `!cancelled()`, so the result has to be asserted
  explicitly rather than left implicit. It gates on the eval rather than on
  **flake-check** because flake-check is skipped whenever a single host fails
  to build, and pushing what *did* build is the whole point of this job.
  Nothing is lost by not gating on evaluation: a tree that does not evaluate
  uploads no `path-*` artifacts, and `push-cache.yml` exits 0 on an empty
  root set rather than falling back to anything.
- The weekly run passes `reset-record: true`, which ignores the pushed-paths
  record and re-offers the whole closure, so anything garbage-collected or
  evicted upstream comes back.

### git-crypt in CI

`secrets/**` is git-crypt encrypted on top of sops. A locked checkout puts
the git-crypt ciphertext into the store where a host puts the decrypted
file, and that one difference changes every sops manifest, `activate`,
toplevel and home generation: CI cached a dozen small paths per host that
no host ever asks for. So the build, home and deploy-checks jobs run
`.github/scripts/git-crypt-unlock.sh` right after checkout, before anything
evaluates the flake.

- The key stays in `.git` for the rest of the job — git's clean filter needs
  it — and goes when the ephemeral runner wipes its work dir on restart.
- No `GIT_CRYPT_KEY` (fork pull requests get no secrets) or no `git-crypt`
  on the PATH falls back to a locked build with a warning. Nothing leaks
  either way; `push-cache.yml` keeps git-crypt files off cachix regardless.
- `flake-check` only evaluates, so it stays locked.
- `weekly-update.yml` also stays locked on purpose: its fix agent works in
  that checkout after reading upstream release notes and issue threads, and
  the key must not be within reach of a prompt-injected agent. The bump's
  merge to `main` is built unlocked by this workflow anyway.

## `push-cache.yml` — reusable cache push

Called by both other workflows. Takes the `path-*` artifacts a build job
uploaded, unions their closures, diffs that against a run-to-run record of
what has already been pushed, and uploads only the difference to
`attic:main` and `cachix:jdguillot` — once, not once per host. Reusable
rather than copied because the diffing is subtle enough that a second copy
would drift.

Callers upload one artifact per successfully built host. The artifact name
only has to match `path-*`; its contents are flattened on download, so a
single bundle artifact containing one file per host works as well as one
artifact per host.

cachix is public and attic is LAN-only, so the two do not get the same
set. `.github/scripts/public-paths.sh` withholds from cachix every store
path holding a git-crypt file and everything whose closure contains one —
the sops files, their manifests, `activate`, each toplevel and home
generation, about a dozen small paths per host. The secret files are read
from `.gitattributes` (`filter=git-crypt`), so encrypting a new file covers
it with no workflow edit, and matched in the store by name, which works
whether or not the build checkout was unlocked. `cachix push` uploads each
path's whole closure, so the script finally re-checks the closure of what it
lets through and fails the job rather than push a secret. A host fetching
from cachix off the LAN builds those few paths itself in seconds.

## `weekly-update.yml` — the weekly bump

Tuesdays at 11:00 UTC, or on manual dispatch. That is 04:00 Pacific now
and 03:00 over the winter — GitHub cron takes no timezone, so the hour is
fixed in UTC and the local time moves with DST. Dependabot cannot do this:
`.github/dependabot.yml` only understands `github-actions`, so without this
workflow `flake.lock` and `.tack/pins.lock.json` move only by hand. The
workflow also pulls in any `staging/*` branch that merges cleanly, so a
week of staged work that is safe to take lands with the week's bump
instead of waiting for its own pull request.

```
scan ──> update ──> cache ──> pr
```

### scan — look before updating

`.github/scripts/merge-staging.sh` walks every `origin/staging/*` branch,
sorted, and attempts a `--no-ff` merge into HEAD. A branch that cannot
merge is skipped and named in the report; the update is not held. The
`updated` job runs the same script against the same starting tree and the
same branches, so it reproduces the same merge result before applying the
bump and building.

`.github/scripts/collect-upstream-signal.sh` walks every direct flake input
and every tack pin and asks GitHub, per source, what landed since the
currently pinned revision and which issues and pull requests were touched in
that window. Direct inputs only: transitive nodes are pinned by their own
flakes and move when the direct input moves, so holding one back means
nothing. The tracked branch or tag comes from the lock's `original` field,
never `locked` — half these inputs pin one (`nixos-25.11`, `legacy-v4`,
`stable`, `v1.1.0`), and comparing those against `HEAD` would diff them
against master. A pin's branch is the last segment of its declared
`github:owner/repo/<branch>` url in the lock's `$declared` map; a tag pin
declares none and is compared against `HEAD`. Both locks record
`lastModified`, which opens each source's issue window.

#### Watched packages

The script above only sees what this repo *pins*. A program that merely
ships inside nixpkgs is not a source: it has no entry in either lockfile,
its version moves when nixpkgs moves, and its own issue tracker belongs to
a repository nothing in the scan reads. nixpkgs also moves thousands of
commits a week, well past the digest's noise cap, so the one commit that
bumps it is not in the digest either.

That gap has a cost: opencode 1.18.30 — which throws before every prompt,
and had been reported dozens of times — arrived in a bump that passed every
gate, because nothing asked its tracker anything.

`.github/scripts/collect-package-signal.sh` closes it for a short,
hand-picked list in `.github/watched-packages.json` (`attr`, the upstream
`repo`, and `why` it is watched). `repo` carries its forge —
`github:anomalyco/opencode` — rather than assuming one: plenty of nixpkgs
packages are developed on GitLab, Codeberg or a project's own forge, and a
bare `owner/repo` would quietly ask GitHub about a repository that is not
there. Only `github:` is implemented; another forge is named in the digest
and skipped, and an entry with no prefix is refused, both of which beat an
empty section that reads as "nothing was filed".

Per entry it evaluates the version at the
pinned nixpkgs revision and at the branch that revision tracks; when they
differ it lists the releases in between and reads the tracker twice — the
threads with the most comments since the current release (the search API's
`sort=comments`, which is what "this release is on fire" actually looks
like), then the most recently touched. Both go into the same `digest.md`
the model reads.

Two deliberate choices. Versions are read straight from a nixpkgs
revision, never through this repo's `nixosConfigurations`: a package pinned
by an overlay would otherwise report its pinned version forever and hide
the upstream moving past the breakage that pinned it. And the root's
nixpkgs is resolved through `.nodes[.root].inputs.nixpkgs` — `.nodes.nixpkgs`
belongs to whichever transitive node claimed the name first, which on this
lock is a months-old revision from another flake.

A watched package cannot be held: holding it means holding `nixpkgs`
entirely. The list is advice to the triage model and to whoever reads the
pull request, and the narrow remedy for a bad release is a `pin` entry in
the workaround register (`docs/WORKAROUNDS.md`, "Pinning a package";
`.github/scripts/pin-package.sh --min-version` writes one), not a hold.

What earns a slot is a program where a bad release is expensive *and* the
breakage would not show up in a build. Most of this repo's fast-moving
software does not qualify, because it comes from flake inputs — niri, DMS,
dgop, dank-greeter, deploy-rs and gaze are all watched already by the
script above. The list is therefore short by construction:

| Package | Why |
|---|---|
| `opencode` | the fix stage runs on it; it ships several times a week |
| `claude-code` | same class: an agent CLI that fails at runtime, not at build time |
| `ollama` | serves the verdict, the release notes and the fix agent — and every one of those fails *open*, so a broken ollama degrades this workflow silently |

Watching all several hundred installed packages would defeat the purpose:
the API traffic aside, the digest would swamp the model's context with
noise and bury the one thing the section was added to surface.

Each entry also reports what this flake *installs*, read through a host's
`pkgs` so overlays apply. When that differs from what the pinned nixpkgs
ships, the package is pinned here and the digest says so. Without it the
section reports a version nothing on these machines runs — and invites the
model to recommend a fix that is already in the tree. `opencode` is exactly
that case today: nixpkgs ships 2.x, these machines run 1.19.0.

The long form goes into `digest.md` for the model; a compact table goes to
`packages.md`, which the scan's job summary and the pull request body both
print. The digest is an artifact nobody downloads, and a check whose result
is only in an artifact is not a check anyone reads.

`.github/scripts/scan-verdict.sh` hands the digest and the staged work to
the local model on this host's loopback Ollama and gets back a list of
inputs to hold at their current revision, plus a short paragraph on how
the staged work interacts with the week's upstream changes — whether an
upstream change in the digest is likely to break something the staged
patch touches. The staged work is given as the commit subjects *and* what
they change (`staged-diff.txt` from `merge-staging.sh`: the file list,
then the patch up to 60 kB, lock files and `secrets/` left out). Subjects
alone invite a guess, and the model is told to claim only what a line of
the patch shows.

It is deliberately not asked whether the staged work needs a reboot or
`--boot`. `boot-requirement.sh` evaluates that, and a sentence from the
model on the same question can only contradict it: asked from subjects
alone, it once reported that a branch setting `boot.kernelPackages` did not
touch the kernel. It is a plain `curl`, not an agent: the job is one
judgement over one bounded document, and Ollama's JSON-schema constrained
decoding makes the answer parseable by construction. The prompt is
`.github/opencode/scan-prompt.md`.

`.github/scripts/scan-release-notes.sh` makes a second Ollama call with a
different prompt (`.github/opencode/release-notes-prompt.md`) and a bounded
digest of the week's upstream changes, and gets back a short markdown
overview of what landed, grouped by this repo's own module families. It
reads `digest-landed.md`: the digest minus every source with no new commits.
Such a source lands nothing, but its section still lists every issue and
pull request touched since it was pinned — ten months of them for an input
that tracks a release tag — and the notes reported that as news. The prompt
also keeps open pull requests out of everything but the closing `> Watch:`
line, and asks for no `nixpkgs` bullet: the package table further down is
the exact record of what nixpkgs changes here. Two calls rather than
extending the verdict: the verdict is constrained-decoded to a schema whose
`holds.name` is an enum over the update-target source names, and the release
notes have no such shape. Keeping them independent means a degraded model
degrades one side and not the other; the failure mode is the same either way
(notes advisory, holds advice, build gate real).

The verdict and the notes both **fail open**. A hold list is advice; the
flake check and the per-host builds are the actual gate, so an unreachable
model or a garbled answer must not stall the week's bump. They record
`degraded: true` or skip the file and proceed without.

Every hold also carries a `repo_symbol`: the option, attribute or module
path whose change is what would break this flake. The model is given the
host list but never the configuration, so it cannot answer the question
that actually decides a hold — does anything here set that option, does
anything here install that package? It names the symbol and
`scan-verdict.sh` looks it up, dropping any hold whose symbol nothing uses
and saying so in the summary. For a hold on `nixpkgs` the symbol is a
package attribute and the lookup is `.github/scripts/closure-has.sh`: the
package's own derivation from each target's `pkgs`, matched against
`nix-store -qR` of every host's system toplevel and every standalone
home's activation package. A package in no closure cannot fail a build
here however broken it is upstream — the fortnight nixpkgs sat held for
go-mockery and typescript-language-server, which only the home closures
carry, is what the check is for. For an option the lookup is a grep scoped
to `*.nix`, skipping `.github/`: an option is used when a configuration
sets it, not when a prompt or a document names it. An empty symbol, or one
under three characters, is left alone — the check only removes holds it
can positively disprove.

#### Container images

The two collectors above see what the lock files pin and what nixpkgs
ships. An image tag in a compose file is neither: `traefik:v3.7` and
`ghcr.io/berriai/litellm:v1.99.0` are pinned by hand and move only when
somebody edits the file, which is how a service sits a dozen releases
behind without anything saying so. `.github/scripts/collect-container-signal.sh`
closes that for every `image:` line in a tracked compose file under
`modules/` or `hosts/`. Only those: a container a host runs outside this
tree is not the repo's to move, and the images inside odysseus's pinned
source tree move with that tack pin.

There is no list to maintain. The compose files are the inventory, and
the rest is derived:

- **The tags a bump may take** come from the shape of the pinned tag: the
  first number stays, every later one is free, the text is literal. `v3.7`
  gives `^v3\.[0-9]+$`, so traefik moves along its v3 minor line and never
  to v4; `v1.99.0` gives `^v1\.[0-9]+\.[0-9]+$`, which keeps litellm inside
  v1 and off its `-rc` and `-dev` tags. A tag with no free number, such as
  `postgres:17-alpine` or `valkey:9`, matches only itself: a moving alias,
  reported as floating and left alone (the host takes the newer build on
  its next `<project>-compose pull`). A version is the run of numbers in
  the tag, so `v3.7` sorts below `v3.10`.
- **The project to read** comes from the image's own
  `org.opencontainers.image.source` label, which ghcr images and most
  official images carry. A label that is not a GitHub repository (a base
  image's, say) is named and not read; an image with no usable label needs
  a `repo=` hint, which can also name a project on a Forgejo/Gitea forge.
- **The files the model is shown** are the compose file and every tracked
  `.nix`, `.toml`, `.yaml`, `.json` or `.conf` beside it.
- **The hosts** are the ones whose compose projects pass the file to
  `-f`. The modules install it as `/etc/<dir>/<file>`, so that suffix in a
  project's `files` is the match: `immich/compose.yaml` belongs to the
  `immich` project and not to `immich-ml`, which a host can run on its
  own. A file no project names that way falls back to the projects named
  after its directory.
- **A placeholder tag** (`@ML_IMAGE_TAG@`) is rendered by the module from
  another pin and is listed as derived, with nothing to read.

Exceptions are declared where they apply, as a `# bump:` comment on the line
above the image. `follows=<image> source=<path> service=<name>` says the tag
is whatever upstream's compose file names beside the followed image's
release: Immich's Postgres build carries extension versions the server
checks at start and updates one way, so the right tag is what
`docker/docker-compose.yml` says at the server release being taken, never
the registry's newest. `pattern=`, `repo=`, `min-age=` override the derived
values (paperclip's CalVer tag widens `pattern=`, since its first number is
the year); `repo=forgejo:<host>/<owner>/<repo>` reads releases and issues
from a Forgejo/Gitea forge's API instead of GitHub's (Forgejo itself, on
Codeberg); `notes-url=` names a file that holds a release's notes when the
release body only links to them, with `{tag}` and `{version}` (the tag minus
a leading `v`) filled per release; `notes-start=` is a regex that drops a
preamble from the release notes (litellm's signing instructions);
`context=` adds files, such as a
host's own config for the service; `skip` excludes the line. `WORKAROUND` fence lines between a hint and its image are
skipped, so a temporary hold (a `skip` waiting on an upstream image) is a
fenced register entry like any other.

The newest matching tag wins unless it is younger than three days
(`CONTAINER_MIN_AGE_DAYS`, or `min-age=` per image), in which case the next
older one does. A release on fire is usually found out within days, and
the bump that would have taken it is only a week away. Age comes from the
earliest stable release on that line — `v3.8.0` for a `v3.8` tag —
and a candidate no release maps to is taken as is: an unknown age is not a
young one. A follower moves only if the image it follows did, and a
follower of a `skip`ped image is reported as skipped with it rather than as
unchecked.

The registry is read with plain `curl` against the OCI distribution API
and an anonymous pull token taken from the registry's own
`WWW-Authenticate` challenge — what `docker pull` sees, and no new tool on
the runner's PATH. Docker Hub returns every tag in one page; ghcr pages at
a thousand, the script follows `Link`, and the calls retry with backoff
because ghcr answers back-to-back anonymous listings with a 429. A
registry that still does not answer leaves the image `unknown` — no bump,
and the table says why. For a tag that moves it then resolves the manifest
and checks that a `linux/amd64` image is behind it: a tag that exists but
lacks the platform pulls fine as far as the registry is concerned and
fails on the host, so the bump is withheld with a ⚠ in the table.

For a project it can read the digest carries the release notes of every stable
release between the two tags, ordered by version so a backport to an
older line does not land between two releases of the line being taken,
the loudest and the most recently touched threads since the current
release — the same two reads as the watched packages — and this
repository's own files for the image.

Two things about those notes are worked out without a model, because they
are where a bump with no build gate is decided:

- **What upstream marks as needing the reader.** Any section under a
  heading that says action required, breaking, deprecated, or an upgrade
  or migration step, and any GitHub alert block of the warning kinds, is
  lifted out of the *untrimmed* body of every release in the window. It
  goes to the model as its own block and into the pull request verbatim,
  above the model's notes and labelled apart from them. "Action required"
  is not something to read from a summary.
- **What the evidence did not cover.** Notes are capped per release
  (16,000 characters), a long window shows only its newest releases, and
  an image may name no repository at all. Each of those is recorded on
  the image (`gaps` in `containers.json`) and printed beside its notes.

A release that `notes-start` does not match keeps its whole body and is
flagged, in the digest and at the top of the pull request. It used to
become an empty body: when LiteLLM renamed its release heading, nine of
ten releases read "No release notes", one of them carrying five
action-required items, and the pull request reported that nothing
breaking was visible. The files are the part the nix scan
does without. There is no build gate behind an image tag: a new tag
renders into a compose file that evaluates and builds exactly as before,
and the first thing that can fail is the container on the host after the
merge deploys. So the model is given what this repo sets, and asked to
match a removed key to a line here.

`.github/scripts/scan-containers.sh` makes one schema-constrained Ollama
call over that digest (`.github/opencode/container-prompt.md`), only when
something moves, and gets back holds plus, per moving image, three
markdown fields: `watch_for`, `before_deploying` and `highlights`.
`before_deploying` is the one the nix bump has no analogue for: a database
or state backup when a release migrates data, a companion that has to move
with it (an Immich server bump moves the mobile app's minimum version), a
config edit that has to land first. It fails open like the other calls,
and a dispatch `hold` naming an image (`immich/immich-server`, the
compose directory and service) lands in this verdict as well as the nix
one.

What cannot be done here is a rehearsal. Starting the new image against
the service's data is the only test that catches a failed schema
migration, and that data lives on the host behind root-owned volumes,
while the runner is a `DynamicUser` without the docker socket, on purpose
(see "What the agent can reach"). Giving it the socket would be root on
`ryzn-server` for every job a public repo can trigger. The safety net is
on the host instead: a compose project with `snapshot.dir` set takes a
read-only btrfs snapshot of its state directory before every start, after
the previous `down`, and `docs/MODULES.md` ("Rollback" under Immich) has
the four commands that put it back. The `before_deploying` note is the
other half.

The long form goes to `digest-containers.md`, kept apart from `digest.md`
so the nix triage does not read release notes for images it cannot hold;
the table goes to `containers.md`, printed by the scan's summary and the
pull request; `containers.json` is what the update job applies.

### update — apply, prove, and adapt

Before anything changes, the job records the two "before" snapshots —
`boot-requirement.sh` and `package-versions.sh`, both below — from the tree
as checked out, which is what the machines run. They are taken ahead of
the `staging/*` merges on purpose. The pull request carries the staged
work and the bump together, so both belong in the "after": recorded after
the merge, a kernel that a staged branch selects sat in the baseline and
was reported as no change, and a staged driver change would not have
raised the `--boot` warning at all.

Then the job re-runs `.github/scripts/merge-staging.sh` against the same
starting tree and the same branch list the scan job used, so it reproduces
the same `staging/*` merge result before doing anything else (the scan
job's working tree died with it). Then
`.github/scripts/apply-updates.sh` runs `nix flake update` with an explicit
name list and `tack update --exclude=<held pins>`, so a hold is a real hold —
that input keeps its revision while everything around it moves. Inputs that `follows` nixpkgs
still move with nixpkgs; holding those back would mean holding nixpkgs.

`.github/scripts/apply-container-updates.sh` then edits the pinned files
for every image the scan marked as moving, minus the container verdict's
holds, minus any whose target lacks a `linux/amd64` image, and minus a
follower whose followed entry did not move. Each edit is read back the
way the collector read the tag, so a line a staged branch changed since
the scan is reported and left alone rather than half-edited. The edits
are what the `changed` gate below sees and what the build renders; an
image bump that cannot be applied is a warning, never a failed week. The
outcome per image goes to `containers-applied.json` for the pull request.

The job then works out whether the tree it is about to push is different
from `main` at all — diffing the working tree (staged merges committed,
bump uncommitted) against `origin/main`. A week where nothing staged and
nothing to bump is a legitimate "open no pull request" outcome, and the
rest of the job — the builds, the cache push, the PR — all key off that
`changed` output, so a no-change week ends as a green run with nothing to
read.

`.github/scripts/check-and-build.sh` then builds every host and every
standalone home configuration, and runs `nix flake check --no-build`
afterwards (see below). The builds are sequential rather than a matrix: the
fix step below needs the failing tree and the failing log in one workspace,
and a matrix job cannot hand its working tree to the next job. It builds
every host even after one fails, so a single run surfaces every breakage the
bump caused.

Before any of that, `.github/scripts/opencode-smoke.sh` runs opencode the
way the fix agent will: the same config, the 27B, the `build` agent with
every tool, through to a reply. Preflight proves opencode is *installed*;
this proves it *works*, and the two are not the same thing — opencode 1.18.30
builds perfectly and throws on every prompt. The full round trip is the
point: opencode can break before the request, while streaming, or while
handling the reply, and only the whole path covers all of those.

What it must not do is read a busy model as a broken opencode. The GPU is
shared, and an earlier version of this check, on the small aux model, once
waited seven minutes in its queue and timed out on a working build. So the
script reads opencode's own logs and has three outcomes:

| Exit | Meaning | Fix stage |
|---|---|---|
| 0 | a reply came back through opencode (8.7 s on an idle 27B) | runs |
| 3 | the request went out cleanly and no reply arrived within 180 s | runs, with a warning: the reply path is unverified |
| 1 | opencode errored, exited without replying, or never sent the request | **skipped** |

It runs unconditionally, on green weeks too. That is the point: the fix
stage is only reached after a build has already failed, so without this a
broken opencode is discovered at the worst possible moment, and a week
where nothing failed never finds out at all. Exit 1 raises a warning
annotation, writes the log tail into the job summary, and skips the fix
step — which would otherwise spend its whole budget producing nothing while
holding the concurrency group and the GPU. The summary then says the
breakage went unexamined, rather than blaming an agent that never ran.

The check tests the opencode on the *runner's* PATH, which comes from
`github-runner.extraPackages` on `ryzn-server`, not from the tree being
built. A pin or upgrade in this repo reaches it only after `ryzn-server` is
rebuilt and each runner has restarted — until then the check is, correctly,
still testing the old build.

If that fails, `opencode run --auto` gets the failure log and
`.github/opencode/fix-prompt.md`. The prompt gives it three legitimate
outcomes and asks it to decide which one it is looking at *before* editing
anything:

- **adapt the repository**, when the error names a file here and the cause
  is that we call something upstream renamed or removed. This is the common
  case and the diff is a few lines.
- **pin one package**, via `.github/scripts/pin-package.sh <attr>
  "<reason>"`, when the failing derivation is a single nixpkgs package this
  flake installs and the error is in upstream's description of it — a stale
  `vendorHash`, its tests failing under the new Go. The script adds a `pin`
  entry to `workarounds.nix` that takes the package from the revision
  `main` has, which is what every host already runs, so nothing moves
  backwards; `package-pins.nix` turns it into an overlay and the entry
  retires itself once the package builds again (`docs/WORKAROUNDS.md`,
  "Pinning a package"). The lock files are untouched and the other
  thousands of packages in the bump still move.
- **hold one input back**, via `.github/scripts/hold-input.sh <name>
  "<reason>"`, when the breakage is wider than one package — an input's
  output that no longer evaluates on its own terms, a tack pin whose
  source no longer builds, a toolchain change that fails several packages
  at once. The script pins that one input to the revision `main` has —
  a pin by copying main's entry back into `.tack/pins.lock.json`, a flake
  input by restoring `flake.lock` and replaying the flake half of the bump —
  so everything else still moves, and
  records the hold for the pull request body.

The dividing question the prompt gives is whether the fix would edit a
description of *upstream's* package or *this repository's* configuration.
Writing a `vendorHash`, hanging an `.overrideAttrs` off someone else's
derivation, or carrying a patch for another project's source is the wrong
side of that line: upstream fixes it within days, and the workaround then
goes stale silently as a mismatch in the other direction. Between pin and
hold the question is the blast radius: one package is a pin, a tree is a
hold, and two broken packages are two pins. `hold-input.sh` is the only
supported way to move the lock files from this step; a hand edit does not
survive the replay.

A package nixpkgs *refuses to evaluate* (marked broken, insecure or
removed) is neither: the prompt sends the agent to the package that pulls
it in, to look for a feature flag that drops the dependency
(`.override { gtkSupport = false; }` is configuration, and permanent).
The `problems.handlers` escape hatch the error suggests is the fallback,
because it stops working once the package is deleted. Before it runs, the
step writes `changed-inputs.txt` (`.github/scripts/changed-inputs.sh`):
every root input and tack pin the bump moved, so the notes name what moved
from the lock's root rather than from whichever `nixpkgs` node the agent
found first.

The re-check after the fix does two things for the register first. A
retirement that was *blocked* -- the host did not evaluate with the
workaround either, usually for the reason the agent was fixing -- is
retried (`check-workarounds.sh --retry-blocked`); if the rebuild then
fails, the tree goes back to a `git stash create` snapshot taken before the
retry, the entry is reported as failed (`--undo-retry`), and the build runs
again, so a retry can never cost the week its bump. Then `--add-new` adds the
entries the agent wrote to the report, which was generated before it ran.

Before it starts, `.github/scripts/root-failures.sh` reduces
`build-failure.log` to `root-failures.md`: each derivation whose own builder
failed (or whose fixed-output hash mismatched) and each evaluation error,
listed once with the targets it broke and the log line where it starts.
`check-and-build.sh` writes a `### target:` line ahead of each target's
stderr so the script can attribute them. A broken package otherwise appears
dozens of times, once per target and once per dependent that failed with it,
and in the 2026-12-29 run the agent was still discovering the third of four
breakages 37 minutes into its hour. The list is uploaded with the run's
report.

The attempt is bounded, and the bound scales with that list: 45 minutes plus
15 per root failure, capped at 120 (`FIX_BUDGET_*` on the step), so a
one-breakage week keeps the hour it always had and a four-breakage week gets
105 minutes. The model is on this host's loopback and shares the GPU, which
puts about two minutes between its steps, so the time a fix needs grows with
the number of breakages rather than with the run. A non-zero
`fix-timeout-minutes` on a manual dispatch replaces the computed value. The
budget is both a `timeout` around the run and a line in the prompt, so the
agent can wind down and write its notes rather than only being killed. The failure mode being
guarded against is not a wrong edit -- a wrong edit fails the re-check and no
pull request opens -- but *no* edit: an agent chasing a bad hypothesis holds
the concurrency group and the GPU indefinitely. On a timeout the step appends
a note saying so, along with the diff it was killed holding, because that
unverified edit is what the re-check then builds — an abandoned experiment
produces an error that looks nothing like the one the bump caused.

It gets three skills, built as `.#ci-agent-skills` and linked into its
opencode config: `nixos-managing` and `nix-flakes` for the repo's own subject
matter, and `diagnosing-bugs` for the discipline a small local model most
lacks -- form a hypothesis, test it, and never conclude from a command whose
stderr was discarded. They share the description clamp in
`lib/clamp-skill-description.nix` with the home catalog.

It gets one MCP server, `nixos` (`mcp-nixos`, on the runner's PATH from the
host's `github-runner.extraPackages`). A bump almost always breaks on an
option or attribute that upstream renamed, and that is a question about what
nixpkgs looks like *now* — the model behind the agent was trained months ago
and would otherwise guess. `--pure` on the run only disables external
plugins; MCP servers are a separate part of the config and still load.

The agent's whole session goes to the job log, which is public along with the
repo. That is deliberate rather than accidental: see "What the agent can
reach" below.

The bump is treated as green only if the flake checked and **every** host
built, before or after that fix. Nothing downstream runs otherwise: no
branch is pushed, no cache push, no pull request, and `main` is untouched.

The *run* still finishes green, though — a bump that does not build is a
normal weekly outcome and a red X would be about upstream, not about this
repository. So `.github/scripts/update-blocked-summary.sh` writes the
outcome into the job summary instead: which targets failed, what nix
reported, whether the fix agent ran, was stopped at its budget, or was never
reached, its `fix-notes.md`, and what happens next. It also raises a warning
annotation, which is what shows on the run itself.

To retry a week that an upstream breakage blocked, dispatch the workflow
again with the **hold** input set to the offending source's name — that is
merged into the triage verdict before `apply-updates.sh` runs, so it wins
over whatever the model decided.

#### The hold ledger

Every run is otherwise the first one it has ever had, which is how a hold
turns permanent: each week holds the same source for the same reason, and no
run can see that the last one did the same. `.github/scripts/hold-ledger.sh`
keeps a `holds.json` on its own branch (`automated/hold-ledger`) recording,
per held source, how long it has stood, why, what upstream issue or pull
request it is waiting on, and how many weeks that has gone without moving.

It is written with git plumbing — `hash-object`, `mktree`, `commit-tree`,
push the ref — so nothing is ever checked out. That keeps it off the
mid-bump working tree, avoids a git-crypt smudge on a branch carrying none
of it, and lets a week that never opens a pull request still record its
state.

The scan reads it before the triage runs, and the model is given the
standing holds as a document alongside the digest. A standing hold is not
carried over automatically: the prompt asks for a fresh decision each week,
and "it was held last week" is explicitly not evidence. The tracked issue
is re-probed each run, so a merged fix releases the hold on its own. A
standing hold on a source that is no longer an input or pin is left out of
that document: the verdict's name enum gives the model nowhere valid to put
it, so it would re-file the hold under some other source's name.

Each run also records what the people in those threads recommend doing
about the hold, printed under "What upstream recommends".
`collect-thread-signal.sh` gathers the evidence deterministically: every
comment with its author's `author_association` and its reactions, the
review verdicts, each issue or PR those comments link to (one hop, no
further), and the maintenance status of any repository they point at,
flake refs included. `recommend-hold.sh` then makes one schema-constrained
call to the local model over that bounded document, failing open like the
scan. The prompt ranks the evidence: a maintainer's statement or approving
review first — maintainers of a project reached through a linked thread
count too — then the outcome of a linked PR or issue, then community
consensus shown by reactions, then single suggestions, labelled as such.

Reactions never outrank the first two because they mislead. When
`sodiboo/niri-flake` stalled, the open fix PR's author offered their own
fork and collected more thumbs-up than a quieter comment pointing at
another fork — but that comment linked a merged niri PR in which the
original flake's maintainer approved the switch. Following one hop is what
finds that.

It is asked every week because a thread keeps moving after the hold
starts; a week the model cannot answer keeps the previous recommendation.
The scan sees it too, and when the recommendation needs a change here —
switching the input's source, say — the summary says the next move is the
reader's. The evidence each run used is in the `update-report` artifact
under `upstream-signal/threads/`.

When a hold reaches `ESCALATE_WEEKS` (three) with nothing having moved
upstream, the report adds a block saying so and listing what a maintainer
would ask for — both revisions, the failure from the run that first held it,
what in this repo triggers it, the smallest reproducer, the nixpkgs rev.
It stops there deliberately: filing on someone else's tracker is a person's
call, and what is actually missing by week three is the report nobody has
written.

A probe that fails is recorded as `unknown` and leaves the stall counter
alone, rather than counting as a quiet week. Silence is what escalates, so
it has to be silence that was actually observed and not a rate limit.

#### The workaround register

`workarounds.nix` at the repo root lists the temporary fixes the tree
carries while waiting on something upstream — the other kind of hold, the
one that lives in code rather than in the lock file. `docs/WORKAROUNDS.md`
has the schema. After the bump and before the build,
`.github/scripts/check-workarounds.sh` asks upstream, per entry, whether the
fix it is waiting on has shipped: a stable release at or past a version, a
merged pull request, a closed issue, a commit now contained in the revision
an input was just bumped to, or a package version as the new nixpkgs
evaluates it. Deterministic, like the rest of the evidence gathering — a
GitHub API call or a `nix eval`, never a judgement — and a probe that
cannot answer is reported as unknown rather than read as "still waiting".

A resolved entry marked `retire = "auto"` is removed by
`.github/scripts/retire-workaround.sh`: every `WORKAROUND(<id>)` ..
`END WORKAROUND(<id>)` block in the files it lists, then its own block in
the register. Deleting a line range is something a plain bash loop gets
right every time, which is more than a model editing Nix can claim, so no
agent is involved. The result is evaluated for the hosts the entry names
and put back untouched if that fails; what survives is built by the same
gate as the bump. A resolved entry marked `manual` — a fix woven through a module,
or one that lives outside the repo, such as a WSL channel on the Windows
host — is reported instead, with its removal notes, every week until
someone deletes the entry. Both reach the job summary, the pull request
body (through `sanitize-refs.sh`, since entries carry upstream URLs) and a
warning annotation on the run.

It runs in the update job rather than the scan because the `commit` probe
has to read the lock after the bump, and because a retirement changes the
tree: the "did anything change" gate that decides whether a pull request
opens comes after it, so a week whose only change is a retired workaround
still opens one. A `manual` entry that resolves on a no-change week shows
only in the job summary and the run's warning.

#### Upstream references never leave a link behind

This repo is public. A full issue URL, or an `owner/repo#123`, inside an
issue, a pull request body or a commit message makes GitHub post a
cross-reference event on the *other* project's tracker — "jdguillot/.dotfiles
mentioned this issue". A private dependency-bump note has no business
turning up in a stranger's notifications, and a bare `#123` has the same
shape with a different target: it links to *this* repo's PR 123.

So the whole pull request body — triage evidence, release notes, the agent's
notes, the held table — goes through `.github/scripts/sanitize-refs.sh`
before `gh pr create`. It wraps every reference in a code span, which
GitHub does not link and does not raise an event for, leaving the text
readable and copy-pasteable. One filter over the finished body rather than
each writer being trusted to have remembered. URLs under this repository
(`GITHUB_REPOSITORY`) are left alone: they reference nobody else, and
wrapping the body's link to its own Actions run broke it.

Commit messages need the same care, and they are where it has actually
leaked: a workaround's commit message named its upstream issue, and the push
put a "referenced" event on that issue. A commit message is plain text, not
markdown, so a code span is no protection there. `sanitize-refs.sh --commit`
spells references out in words instead (`owner/repo issue 123`), and the
tracked `.githooks/commit-msg` hook runs it on every commit made in a clone
whose `core.hooksPath` is `.githooks` — the Home Manager git module sets that
for `~/.dotfiles`. A hook is client-side, so a clone without it (or a commit
made with `--no-verify`) is not covered.

Job summaries, artifacts and the ledger file are not issue bodies and raise
no events, so those keep their real URLs. The workflow's own commit
messages (`chore: weekly update`, the ledger's) are fixed strings with none.

#### What the agent can reach

The runner is a systemd `DynamicUser` with `ProtectHome`, `ProtectSystem=strict`
and `NoNewPrivileges`, ephemeral, and **not** in `nix.settings.trusted-users`.
So although ryzn-server can decrypt `secrets/secrets.yaml`, the agent cannot:

- every sops secret lands as `0400 root:root` under `/run/secrets`, and
  `/run/secrets.d` is `drwxr-x--x root:keys` — traversable, not readable;
- both age key sources (`/var/lib/sops-nix/key.txt` and the host ed25519 key)
  are `0600 root`, so it cannot decrypt the checked-in ciphertext either;
- `ProtectHome` hides `/home` and `/root`, so no user's tokens are in reach.

What it *can* read is `/nix/store` and the checkout, both already public. The
one credential in its environment is the workflow's `github.token`, carried in
`NIX_CONFIG` for flake fetches; Actions masks it in logs, and it is scoped to
this repo's `contents`/`pull-requests`.

The one group it is in beyond its own is `deptui-agent`'s
(`github-runner.extraGroups`), for the kick in `ci.yml`. That socket is
the agent's full control surface — pause, cancel, approve as well as kick —
but none of it names a ref: the worst a job can do is deploy, or hold back,
whatever `latest` already points at, and moving `latest` needs the same
`contents: write` a job already has.

That is the whole reason the transcript can go to a public log: there is
nothing in the agent's reach that is not already published. If that stops
being true — a secret widened to a group the runner is in, a job that hands
it a real credential — the transcript has to stop being printed before the
secret is added, not after.

### How the bump has to be applied

`apply-updates.sh` hands tack the whole pin set in one `tack update`, minus
the holds. The vendored pins are a dozen strangers' repositories, and tack
keeps going past one it cannot reach: that pin keeps its current revision --
the same outcome as being held back -- prints `<name>: FAILED:`, and is named
in the job summary. Any other nonzero exit (a `pins.toml` tack cannot read)
fails the bump. Names are never passed: `tack update <name>` moves a frozen
pin, and the unnamed run is what leaves `b2-mcp` and `truenas-mcp` alone. tack
resolves every pin through the GitHub API, so the step carries `GH_TOKEN`;
tack does not read the token in `NIX_CONFIG`. `GIT_HTTP_LOW_SPEED_*` is set
so a stalled git remote gives up in about thirty seconds instead of git's
five-minute default; a slow but progressing fetch is left alone.

`nix flake check` runs **last**, after every host and home has been built,
not first. Evaluating a flake output can need a store path realised --
hermes-agent is uv2nix, which is import-from-derivation throughout -- and
`--no-build` refuses to realise it. The check then fails with `path '...' is
not valid` naming something that has nothing to do with the bump, and passes
on a re-run once the builds have populated the store. That cost one run an
hour of a fix agent chasing a phantom. The cheap `nix eval` of the host and
home lists stays up front as the fail-fast gate, and a genuinely broken
evaluation still fails the per-host build, with a better message.

It runs with `--show-trace`; the per-host `nix build` calls do
not. A failing build already names the offending file and line, and the trace
only adds nixpkgs-internal frames that crowd the log's trim window. The check
is the opposite case: it truncates its own trace by default and tells you to
pass the flag, and its errors reach you through a module chain that the
untraced output never names.

`.github/scripts/boot-requirement.sh` records `kernel`, `initrd`, the
modules tree, the kernel version and the out-of-tree driver versions for
every host before the staging merges and the bump, and again after both. It
is pure evaluation — no building — and the result goes in the pull request
body. This is a deterministic check on purpose, not something the triage
model is asked to judge.

It reports two different things, and keeping them apart matters because
conflating them makes almost every week look like it needs manual work:

- **Reboot when convenient.** `kernel`, `initrd` or the modules tree moved.
  The table gives the kernel version on each side, and marks a move to a
  new series (6.18 to 7.3, as opposed to 6.18.58 to 6.18.63): still a
  pending reboot, but a different kernel rather than a patched one, and
  the one case where something in the change works only after the reboot.
  The new kernel is installed and the bootloader points at it; the machine
  keeps running the old one until it reboots. `switch` is right here, and
  `--boot` would not help — both install the kernel, and only the reboot
  runs it. This is an ordinary NixOS pending reboot and needs no
  deploy-time action. Nearly every nixpkgs bump lands here.
- **Deployed with `--boot`; reboot afterwards.** An out-of-tree module's
  *driver version* moved. Only then does `switch` actively break: the new
  userspace library and the still-loaded module disagree on version, NVML
  refuses to initialise, and `nvidia-container-toolkit-cdi-generator` fails
  activation and takes docker, traefik, litellm and odysseus with it —
  deploy-rs then rolls the whole thing back. Merging handles it: the
  CI deploy job's `boot-next.sh` compares each host's drivers at the
  revision it runs (deptui-agent's `deployed_rev`) with the new one, and
  marks a host whose drivers moved `deptui-agent boot-next` before the
  kick. The agent sends its system profile with `--boot` (home still
  switches) and keeps doing so until it sees the host booted into that
  entry. The person's part is the reboot.

The driver version is compared with the kernel suffix stripped. A
kernel-module derivation is rebuilt and renamed for every kernel bump even
when the driver is untouched, so `595.99.02-6.18.49` and `595.99.02-6.18.50`
are the same driver: a module loaded from one works against userspace from
the other. Without the strip, every kernel bump would be reported as a
driver bump. `ryzn-server` (nvidia-open) is the only host in the fleet with
an out-of-tree module at all.

WSL hosts are skipped: they boot the Windows kernel, `boot.kernel.enable` is
false, and `system.build.kernel` / `initialRamdisk` are never defined there —
evaluating them is a hard error, not an empty result. They are recorded as
unchanging and always listed as switch-only.

### What the bump changes, package by package

`.github/scripts/package-versions.sh` takes the same before/after shape and
applies it to what the flake installs: `environment.systemPackages` for
every host, `home.packages` for every standalone home configuration, each
recorded as a `pname → version` map. The diff of the two snapshots is the
exact set of version changes this bump puts on these machines, and it goes
in the pull request body next to the reboot notes.

It exists because the upstream digest cannot answer this. nixpkgs moves
several thousand commits a week, past the digest's noise cap, so the scan
sees a count and a handful of subjects — nearly all for packages nothing
here installs. Inverting the question removes both problems at once: there
is no list to maintain, because the set comes from the configurations, and
no judgement about relevance, because everything in it is installed.

`pname` and `version` when the derivation has them, `builtins.parseDrvName`
on `name` when it does not — otherwise a package without `pname` records as
`hello-1.0` with an empty version and reads as newly added every week. Only
targets present in both snapshots are compared: the tree is the same either
side of the bump, so a missing one means an evaluation failed, and reporting
every package on that host as added would bury the real diff.

The `Where` column reads `all` when a package moved everywhere it is
installed, and names the targets otherwise — which is how a package held at
a different version on one host shows up. Packages that made the same move
on the same machines share a row: a desktop's forty components going from
6.8.2 to 6.8.3 is one fact, and the one-per-package list sits under a fold
below the table. A move in the leading version number (the minor, under
0.x) is in bold and sorted first, since that is where a release is allowed
to break things. The table is capped (80 rows by default,
`PACKAGE_ROW_CAP`) with the remainder collapsed into a count; a
toolchain-wide nixpkgs bump moves hundreds of versions and a pull request
body has a size limit. A target that evaluated on only one side is named
under the table instead of being compared.

Evaluation only, no building: measured at 2m15s across the fourteen targets,
twice, against a job that already builds fourteen closures. Both steps are
`continue-on-error` — this is a report, and a report must not cost the week
its bump.

### cache and pr

The cache push is the same reusable workflow `ci.yml` uses, so the
closure is already in `attic` and `cachix` before anyone reads the PR — a
switch on the other machines pulls rather than builds. The PR job waits for
it but does not require it; a cache hiccup should not cost the week its pull
request, and the body says so if the push did not succeed.
The branch is pushed from the **update** job, not the PR job, because the
agent's fix lives in that working tree and only that job has it. A branch
push is not a pull request, and it only happens once the tree is green
*and* different from `main`. It runs `nix fmt` just before the commit:
a retired workaround leaves whatever line breaks its fence had, and the
agent edits without a formatter, so the PR would otherwise fail the
**formatting** job. The PR job also requires the update job itself
to have succeeded: `green` is set before the push, so a rejected push would
otherwise still reach it. It edits only an *open* pull request on the
branch — `gh pr edit <branch>` also matches last week's merged one, and once
rewrote its description.

The PR body, when one opens, is assembled by `.github/scripts/pr-body.sh`,
a script rather than a workflow step so that it can be rebuilt from a
downloaded run (`gh run download <run> -D run`, then
`pr-body.sh run/upstream-signal run/update-report`).

It opens with **Before you merge**, written by
`.github/scripts/needs-attention.sh` from what the other scripts recorded
as JSON, with no model involved. *Needs you* lists a host that needs a
reboot after a `--boot` deploy, a host moving to a new kernel series, a bumped
image whose release notes carry a section upstream marks as needing
action, a step the container model lists before deploying, every hold, a
workaround fixed upstream and still in the tree, a staged branch that did
not merge, a change made by the fix agent. *Not checked this week* lists
what a check could not see: a model that did not answer, a registry or an
upstream that could not be read, an image with no notes, a `notes-start`
hint that stopped matching, an evaluation that failed on one side, an
opencode smoke test that did not pass. Every model call and most
collectors fail open, so without the second list a week of missing
evidence reads exactly like a clean one. When both lists are empty the
block says so and names what was checked; that is the state in which the
rest of the body is optional reading.

Below it: the staged-branch report, the files the staged work changes,
and the list of commits that landed; the triage summary and its `staged_notes`
paragraph; the held-back table, if anything was held; a second table for
anything the fix agent held *after* the build failed; the ledger's standing
holds with how long each has stood; the release-notes
overview of what landed upstream, grouped by this repo's own module
families; the containers section — the watched-images table, the model's
summary, and per bumped image what to watch for, what to do on the host
before deploying and what is new (`container-notes.sh`, which also prints
the scan's preview, so the two cannot drift); the "how to apply" section
from `boot-requirement.sh`; the table of package versions this bump
changes; and the fix agent's note, if the bump needed an in-repo change.
Each section is omitted when it has nothing to say, so a clean week reads
clean. Past 58,000 bytes the one-per-package list is dropped, and past
that again the body is cut with a pointer to the artifacts: GitHub refuses
a body over 65,536 characters, and a refused body is a week with no pull
request.

The PR is opened with `PERSONAL_ACCESS_TOKEN` where it exists. A pull
request opened with the default `GITHUB_TOKEN` does not trigger other
workflows — GitHub suppresses that to avoid recursive runs — so `ci.yml`
would never post a status on it. The builds in the update job already proved
the tree; the PAT is so the PR visibly shows it.

The same PAT pushes the branch, and it needs the `workflow` scope (a
fine-grained token: **Workflows: read and write**). Without it GitHub
rejects any push whose diff touches `.github/workflows/`, which a staged
branch that changes this workflow does.

Manual dispatch takes three inputs: `skip-scan` bumps everything without the
triage pass, `fix-timeout-minutes` sets the fix agent's budget (0, the
default, scales it with the root failures), and `hold`
takes a space-separated list of sources — flake inputs, tack pins or
watched containers — to hold regardless of what the triage says.

## `docs-refresh.yml` — the weekly docs refresh

Mondays at 10:30 UTC, or on manual dispatch. Refreshes `README.md` and
`docs/*.md` against the repo's actual state by asking the local model (same
Qwen3.8 27B on loopback Ollama, via `opencode run --auto --agent build` with
the prompt in `.github/opencode/docs-refresh-prompt.md`) to read the git
history since the last refresh and update the docs to match.

The job checks out `main` cleanly (`fetch-depth: 0` for a real history),
asks the model to edit the docs in place, then commits and force-pushes
the running branch. There is no `git rebase -i origin/main` on a long
running branch as the previous implementation had — that conflicted on
nearly every second run because the running branch's docs and `main`'s
disagreed on the same hunks, and a conflict has no resolution strategy in
CI. Force-push from a clean checkout is the whole point of this rewrite.

`markdownlint README.md docs/*.md` runs once, after the model's work, and
is **advisory**, not a gate: a single stray violation does not kill the
run or open a follow-up model call to fix it. The pull request opens with
whatever the model produced and whatever the linter flagged, and a human
reviews the diff before merging. That is the right shape for a docs
refresh: the model is the one author, not a fixer, and the lint pass is
only there to make the diff visibly consistent.

The runner's `extraPackages` gained `markdownlint-cli` for this job. The
agent gets the same `nixos` MCP server (the `mcp-nixos` binary on the
runner's PATH) the fix agent has, so it can question its own memory of
upstream option names when writing `docs/MODULES.md` and
`docs/HOME-MANAGER.md`. The prompt tells it to fetch the current upstream
docs before linking an option it is not sure about, because a wrong option
name in a doc is worse than no link.

The pull request is opened on a dedicated `auto/doc-refresh` branch, force
pushed from each run. It is a separate branch from the weekly bump's
`automated/weekly-update`, so a docs change does not ride along with a
lock bump and vice-versa.

## Secrets

| Secret | Used by | What it is |
|---|---|---|
| `ATTIC_TOKEN` | `push-cache.yml` | push token for `attic.cyberfighter.space`, cache `main` |
| `CACHIX_AUTH_TOKEN` | `push-cache.yml` | push token for the `jdguillot` cachix cache |
| `PERSONAL_ACCESS_TOKEN` | `weekly-update.yml`, `docs-refresh.yml` | fine-grained PAT, contents + pull-requests write, so the weekly PRs trigger CI |
| `GIT_CRYPT_KEY` | `ci.yml` (build, home, deploy-checks) | the repo's git-crypt key, base64 (`git-crypt export-key - \| base64 -w0`); see "git-crypt in CI" |

The triage and fix models need no secret at all: Ollama is on the runner
host's loopback and is unauthenticated there.
