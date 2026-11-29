# Workarounds

`workarounds.nix` at the repo root is the register of temporary fixes this
tree carries while waiting on something upstream: an override, a patch, a
mount, a version pinned in code, or a setting on a machine this repo does
not manage. Each entry says what it works around, where the code is, what
upstream event ends it, and what removing it takes. The weekly bump
(`docs/CI.md`, "The workaround register") probes every entry against
upstream and retires the ones it can; the rest it keeps reporting until a
person deletes them.

Held *inputs* are a different mechanism. A flake input or tack pin that
cannot move this week is a hold, kept in the hold ledger by the weekly
workflow itself. The register is for code: something written into this
repository, or done to a host, that would not exist if upstream were fixed.

## Why a register

A workaround is written once, with the reason fresh in mind, and then
outlives the reason. Nobody re-reads a `fileSystems` block to check whether
the WSL release that made it necessary is still the one installed. The
register turns "remember to remove this" into a probe that runs every week,
and the marker comments turn removal into deleting a line range instead of
re-deriving what the fix touched.

## Recording one

1. Fence every block the workaround adds with a marker pair, in whatever
   comment syntax the file uses:

   ```nix
   # WORKAROUND(<id>)
   fileSystems."/mnt/shared_memory" = { ... };
   # END WORKAROUND(<id>)
   ```

   The markers are literal text; `retire-workaround.sh` matches them as
   fixed strings and deletes from the start line through the end line,
   inclusive, so the block has to be a contiguous, self-contained range
   whose removal leaves valid code behind. A workaround that is a changed
   value, or a fix woven through a module, cannot be fenced that way — it
   is a `manual` entry (below) and the markers only need to say where it
   is.

2. Add the entry to `workarounds.nix`, fenced by the same pair so the
   retirer can remove it along with the code:

   ```nix
   # WORKAROUND(<id>)
   <id> = {
     title = "one line, what it is";
     added = "YYYY-MM-DD";
     hosts = [ "work-nix-wsl" ];   # affected hosts; [ ] means all
     problem = ''what breaks, and why upstream is at fault'';
     workaround = ''what was put in place, and where'';
     files = [ "hosts/work-nix-wsl/configuration.nix" ];   # each carries the marker pair
     upstream = {
       issue = "https://github.com/owner/repo/issues/N";   # optional
       fix = "https://github.com/owner/repo/pull/N";       # optional
     };
     pin = { ... };        # optional: a package kept at an older nixpkgs, see below
     resolved = { ... };   # the probe, see below
     retire = "auto";      # or "manual"
     removal = ''what removing it takes, for a person'';
   };
   # END WORKAROUND(<id>)
   ```

   Upstream URLs are fine here. Files on a branch raise no cross-reference
   events; the weekly pull request body is passed through
   `sanitize-refs.sh` before those URLs reach it.

3. `git add` the register and the files, as with any new tracked content.
   The commit message is the one place the upstream reference must not
   go as a link: a URL or `owner/repo#N` there puts a "referenced" event on
   the upstream issue when pushed. Write `owner/repo issue N`, or point at
   the entry id. The `.githooks/commit-msg` hook rewrites any that slip
   through (`docs/CI.md`, "Upstream references never leave a link behind").

The id is a short kebab-case slug, used in the markers and the reports.
Prose fields are for the person reading the weekly report months later and
for whoever has to remove the thing; write them for someone who has not
seen the original failure.

## The `resolved` probe

What the weekly run checks, deterministically, to decide the fix has
shipped. One of:

| `kind` | Fields | Resolved when |
|---|---|---|
| `release` | `repo`, `minVersion`, `prerelease` (default `false`) | `owner/repo` has a non-draft release with a tag at or past `minVersion`. With `prerelease = false`, only stable releases count. |
| `pr` | `url` | the pull request is merged |
| `issue` | `url` | the issue is closed |
| `commit` | `input`, `sha` | the flake input named `input` is pinned, after this week's bump, to a revision that contains `sha` |
| `package` | `attr`, `minVersion`, `input` (optional) | `pkgs.<attr>.version` evaluates, on the entry's first host, to `minVersion` or later. With `input`, the version is read from that flake input directly instead — required whenever the workaround IS an overlay, since the entry's own overlay would otherwise pin the probe to the held version forever. |
| `builds` | `attr`, `input` (default `nixpkgs`) | `<attr>` builds again at the revision the lock now pins `input` to: substitutable from the cache (`nix build --max-jobs 0`), or built locally within `PROBE_BUILD_TIMEOUT` (default 900 s). Read from the input directly, never through a host, for the same reason as `package` with `input`. The probe for a `pin` taken because the package stopped building. |

`commit` is the one to reach for when a nixpkgs or module fix has merged
and the question is whether it has reached the branch this repo tracks.
`pr` alone answers "is it merged", which is usually weeks earlier than
"is it in my pin".

A probe that cannot answer — a rate limit, an attribute that does not
evaluate — is reported as `unknown`, never as still waiting. Version
comparison strips a leading `v` and compares numerically, component by
component.

## `retire`

- `auto`: when the probe resolves, `retire-workaround.sh` deletes every
  fenced block in `files` and the entry's own block in the register, then
  evaluates each host in `hosts` (every host, when the list is empty). If
  anything fails to evaluate the files are put back exactly as they were
  and the report says so. A host that fails to evaluate with the entry
  back in place too is broken by something else: the removal is reported
  as *blocked* (exit 3) rather than failed, and the weekly run retries it
  after the fix stage makes the tree evaluate, keeping it only if the
  rebuild passes. What survives evaluation is built by the same gate as the
  bump, and lands in the weekly pull request with a "Workarounds" section
  explaining the removal.
- `manual`: the run reports the entry as fixed upstream, prints `removal`,
  and raises a warning annotation, every week until the entry is deleted.
  For a fix that the markers cannot capture, and for anything outside this
  repository — the first entry, a WSL channel switch on a Windows host, is
  one of those.

`auto` is only safe when the probe proves the fix is in what this tree
runs. An issue closing, or a pull request merging, says nothing about an
exact-tag pin (an Immich image, say) having moved to a release that
carries it; deleting the workaround on that signal re-exposes the bug.
Those entries are `manual` unless the probe reads the pin itself.

## Pinning a package

A nixpkgs package that stops building, or whose new release is broken,
does not need `nixpkgs` held: one or two of those a week would keep the
whole of nixpkgs bouncing between holds. The entry carries a `pin` block
instead, and `package-pins.nix` turns every `pin` in the register into one
overlay on every host and standalone home:

```nix
pin = {
  attr = "go-mockery";                 # top-level nixpkgs attribute
  rev = "<nixpkgs commit>";            # where to take it from
  narHash = "sha256-…";                # that revision's narHash, as flake.lock records it
  version = "3.7.5";                   # what that gives, for the reader
};
```

`builtins.fetchTree` with the narHash is pure, so no flake input is added
and `flake.lock` does not move; one nixpkgs import per distinct `rev`,
with the host's own nixpkgs config, so unfree and platform settings carry
over. Top-level attributes only: `python3Packages.foo` cannot be pinned
this way.

The revision is always the one `main`'s lock had when the pin was taken,
which is the revision every host built and runs. That is the rule that
keeps a pin safe: a bump that failed to build never deployed, so pinning
to the previous lock changes nothing on the machine, and a package with
state — a database, a profile directory — is never started on an older
version than the one that wrote that state. `nixpkgs-stable` is not an
anchor for the same reason: its version may be older than what runs.

The one exception is a *forward* pin: a stateless tool the tree needs a
newer release of than the lock carries, taken from a later nixpkgs
revision (`tack-2-forward-pin` is one). It has no state for an older
version to have written, and its probe is `package` with `input =
"nixpkgs"`, so it retires itself once the lock catches up.

`.github/scripts/pin-package.sh <attr> "<reason>" [<url>]` writes the
entry: it reads the revision and narHash of the root's `nixpkgs` input from
`origin/main`'s lock (and this bump's revision from the working tree's, for
the problem text), checks
with `closure-has.sh` that some host or home actually installs the package
(a failure in a package nothing installs is a failure in something else),
appends the entry with a `builds` probe and `retire = "auto"`, and proves
the pin took by evaluating the package's version through the flake before
keeping the edit. The reason describes the failure only; one that names a
revision is refused, because the lock has several `nixpkgs` nodes and a
hand-copied hash is easily the wrong one. `--min-version <v>` swaps the probe for `package` with
that version, for a release that builds but is broken at run time. The fix
stage of the weekly bump runs it (`docs/CI.md`, "update — apply, prove, and
adapt"); it works the same by hand.

Retiring a pin is deleting its entry: `files` is empty because nothing
outside the register is fenced, so the weekly run's `auto` retirement, or a
person, removes the block and the overlay loses the attribute. The first
entry of this kind is `opencode-v2-no-lsp`, which is `manual`
because the migration it waits on needs hand work no probe can do.

## Doing it by hand

```bash
# what the weekly run would see, without changing anything
.github/scripts/check-workarounds.sh && cat workarounds-report.md

# remove one auto entry now, with the same checks the run applies
.github/scripts/retire-workaround.sh <id>

# pin one nixpkgs package at main's revision, with the checks the fix stage applies
.github/scripts/pin-package.sh <attr> "<what is broken upstream>" [<url>]

# which hosts and homes install a package (what the scan's hold check and pin-package.sh ask)
.github/scripts/closure-has.sh <attr>
```

Both need `gh` authenticated for the GitHub probes. `check-workarounds.sh`
does retire `auto` entries whose probe resolves, so read the report from
a run before relying on it as a dry run; `git checkout -- .` puts back
anything it removed.
