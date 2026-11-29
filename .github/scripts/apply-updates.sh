#!/usr/bin/env bash
# Applies the week's bump: every direct flake input and every tack pin
# except the ones the scan held back.
#
# Both tools take an explicit name list, so a hold is a real hold -- the
# input keeps its current revision while everything around it moves. Inputs
# that `follows` nixpkgs still move with nixpkgs; holding those back would
# mean holding nixpkgs.
set -euo pipefail

# git's own stall timeout is five minutes per remote, which is five minutes
# of a weekly job spent on a host that is simply not answering. Abort a
# connection that stops making progress instead; a fetch that is merely slow
# still counts as progress and is left alone.
export GIT_HTTP_LOW_SPEED_LIMIT=1000
export GIT_HTTP_LOW_SPEED_TIME=30

OUT_DIR="${OUT_DIR:-upstream-signal}"
verdict="$OUT_DIR/verdict.json"
sources="$OUT_DIR/sources.json"

held=$(jq -r '[.holds[].name] | join(" ")' "$verdict")
echo "held back: ${held:-(nothing)}"

# Direct inputs come from the lock rather than sources.json so a non-GitHub
# input, which the scan cannot gather evidence for, still gets bumped.
mapfile -t flake_inputs < <(
  jq -r --argjson h "$(jq '[.holds[].name]' "$verdict")" \
    '.nodes[.root].inputs | keys[] | select(. as $n | $h | index($n) | not)' flake.lock
)
mapfile -t held_pins < <(
  jq -r --argjson h "$(jq '[.holds[].name]' "$verdict")" \
    '[.[] | select(.kind == "pin") | .name][] | select(. as $n | $h | index($n))' "$sources"
)
pin_count=$(jq '[.[] | select(.kind == "pin")] | length' "$sources")

if [ ${#flake_inputs[@]} -gt 0 ]; then
  echo "::group::nix flake update (${#flake_inputs[@]} inputs)"
  nix flake update "${flake_inputs[@]}"
  echo "::endgroup::"
else
  echo "every flake input was held back"
fi

# One `tack update` over every pin but the held ones. It keeps going past a
# pin it cannot reach -- that pin keeps its revision and prints
# `<name>: FAILED: ...` -- and skips frozen pins, which naming a pin would
# move. Any other nonzero exit (a pins.toml it cannot read) fails the bump.
# SKIP_PINS=1 is hold-input.sh replaying a flake hold over pins already moved.
if [ "${SKIP_PINS:-0}" = 1 ]; then
  echo "pins left as this run already moved them"
elif [ "$pin_count" -gt "${#held_pins[@]}" ]; then
  echo "::group::tack update (${#held_pins[@]} of $pin_count pins held)"
  exclude=()
  if [ ${#held_pins[@]} -gt 0 ]; then
    exclude=("--exclude=$(IFS=,; echo "${held_pins[*]}")")
  fi
  log=$(mktemp)
  status=0
  tack update "${exclude[@]}" >"$log" || status=$?
  cat "$log"
  echo "::endgroup::"

  mapfile -t unreachable < <(sed -n 's/^\([^:[:space:]]*\): FAILED:.*/\1/p' "$log")
  rm -f "$log"
  if [ "$status" -ne 0 ] && [ ${#unreachable[@]} -eq 0 ]; then
    echo "::error::tack update failed (exit $status) without naming a pin"
    exit "$status"
  fi

  if [ ${#unreachable[@]} -gt 0 ]; then
    {
      echo "## Pins left at their current revision"
      echo ""
      echo "Unreachable while this ran: \`${unreachable[*]}\`"
      echo ""
      echo "Nothing is wrong with the repository -- these keep the revision"
      echo "they already had, and the next run will pick them up."
    } >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"
    echo "::warning::pins left unchanged, unreachable: ${unreachable[*]}"
    # For the pull request, which the job summary does not reach.
    printf '%s\n' "${unreachable[@]}" > unreachable-pins.txt
  fi
else
  echo "every pin was held back"
fi

git --no-pager diff --stat -- flake.lock .tack/pins.lock.json
