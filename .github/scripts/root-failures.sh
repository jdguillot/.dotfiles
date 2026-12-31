#!/usr/bin/env bash
# Lists each distinct root failure in build-failure.log once, with the
# targets it broke and the log line where it first appears.
#
# A broken package fails every target that installs it, and each of those
# fails a chain of dependents ("1 dependency failed") on the way up, so the
# raw log repeats one breakage dozens of times. The fix agent read it slice
# by slice and found the last of four breakages 37 minutes into a 60 minute
# budget; this hands it the complete list up front.
#
# Roots are derivations whose own builder failed or whose fixed-output hash
# mismatched, plus, for a target that failed without building anything, the
# innermost evaluation error. Targets come from the `### target:` markers
# check-and-build.sh writes; a log without them reports targets as unknown.
#
# Usage: root-failures.sh [--count] [<log>]   (default log: build-failure.log)
set -euo pipefail

count=false
if [ "${1:-}" = --count ]; then count=true; shift; fi
log="${1:-build-failure.log}"
[ -f "$log" ] || { echo "root-failures.sh: no $log" >&2; exit 1; }

awk -v count="$count" -v logname="$log" '
function add(key, kind, desc, line) {
  if (!(key in seen)) {
    seen[key] = 1; order[++n] = key
    kinds[key] = kind; descs[key] = desc; lines[key] = line
  }
  if (!((key, target) in hit)) {
    hit[key, target] = 1
    targets[key] = (targets[key] == "" ? "" : targets[key] ", ") target
  }
}
function close_section() {
  # A target that built nothing failed at evaluation: its last error line is
  # the innermost one, the message that names the cause.
  if (section_open && !section_built && last_err != "")
    add("eval:" last_err, "eval", last_err, last_err_line)
  section_built = 0; last_err = ""; last_err_line = 0
}
BEGIN { target = "unknown"; section_open = 1 }
/^### target: / {
  close_section(); target = substr($0, 13); section_open = 1; next
}
/^failed to build: / { next }
/error: Cannot build \x27/ {
  section_built = 1
  drv = $0; sub(/.*Cannot build \x27/, "", drv); sub(/\x27.*/, "", drv)
  pending_drv = drv; pending_line = NR; next
}
pending_drv != "" && /Reason: / {
  if ($0 ~ /builder failed/) {
    reason = $0; sub(/.*Reason: /, "", reason); sub(/\.$/, "", reason)
    add("drv:" pending_drv, "build", reason, pending_line)
  }
  pending_drv = ""; next
}
/hash mismatch in fixed-output derivation \x27/ {
  section_built = 1
  drv = $0; sub(/.*derivation \x27/, "", drv); sub(/\x27.*/, "", drv)
  add("drv:" drv, "build", "hash mismatch in fixed-output derivation", NR); next
}
# Older nix: one line per failed builder.
/error: builder for \x27[^\x27]*\x27 failed/ {
  section_built = 1
  drv = $0; sub(/.*builder for \x27/, "", drv); sub(/\x27.*/, "", drv)
  reason = $0; sub(/.*\x27 /, "", reason)
  add("drv:" drv, "build", reason, NR); next
}
/^ *error: / {
  msg = $0; sub(/^ */, "", msg); last_err = msg; last_err_line = NR
}
END {
  close_section()
  if (count == "true") { print n; exit }
  printf "# Root failures\n\n"
  if (n == 0) {
    printf "None recognised in `%s`. Read the log itself; its last line names the targets that failed.\n", logname
    exit
  }
  printf "%d distinct root failure%s in `%s`. ", n, (n == 1 ? "" : "s"), logname
  printf "Every failing target traces to one of these; a derivation that failed only because a dependency did is left out.\n\n"
  for (i = 1; i <= n; i++) {
    k = order[i]
    if (kinds[k] == "build") {
      d = substr(k, 5); name = d; sub(/^\/nix\/store\/[a-z0-9]+-/, "", name); sub(/\.drv$/, "", name)
      printf "%d. **`%s`**: %s (log line %d)\n", i, name, descs[k], lines[k]
      printf "   - targets: %s\n   - drv: `%s`\n", targets[k], d
    } else {
      printf "%d. **evaluation**: `%s` (log line %d)\n", i, descs[k], lines[k]
      printf "   - targets: %s\n", targets[k]
    }
  }
}
' "$log"
