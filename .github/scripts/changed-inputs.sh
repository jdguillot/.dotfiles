#!/usr/bin/env bash
# Lists every root flake input and tack pin the working tree moved relative
# to a base ref, one per line with short old -> new revisions. The fix agent
# reads it so its notes name what moved instead of inferring it from the
# failure, and so it never mistakes a transitive `nixpkgs` node for the root's.
#
# Usage: changed-inputs.sh [<base ref>]   (default: origin/main)
set -euo pipefail

base="${1:-origin/main}"

jq -rn --argjson old "$(git show "$base:flake.lock")" --slurpfile new flake.lock '
  $new[0] as $new |
  def at($l; $k): ($l.nodes[$l.root].inputs[$k] // null | if type == "array" then .[0] else . end) as $n
    | if $n == null then null else ($l.nodes[$n].locked | .rev // .narHash) end;
  $new.nodes[$new.root].inputs | keys[] as $k
  | [at($old; $k), at($new; $k)] | select(.[0] != .[1])
  | "flake input \($k): \(.[0] // "added" | .[0:12]) -> \(.[1] // "removed" | .[0:12])"'

if [ -f .tack/pins.lock.json ]; then
  jq -rn --argjson old "$(git show "$base:.tack/pins.lock.json" 2>/dev/null || echo '{}')" \
         --slurpfile new .tack/pins.lock.json '
    $new[0] | to_entries[] | select(.key | startswith("$") | not)
    | select(.value.rev != ($old[.key].rev // null))
    | "pin \(.key): \($old[.key].rev // "added" | .[0:12]) -> \(.value.rev // "?" | .[0:12])"
      + (if .value.tag then " (\($old[.key].tag // "-") -> \(.value.tag))" else "" end)'
fi
