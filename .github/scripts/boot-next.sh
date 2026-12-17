#!/usr/bin/env bash
# Before the deploy agent takes a new revision, marks every host that cannot
# `switch` to it: an out-of-tree driver whose version differs between the
# revision the host runs (the agent's deployed_rev) and this one. Those hosts
# get `deptui-agent boot-next`, so the agent installs the generation as the
# next boot entry -- and keeps doing so until the host reboots into it --
# instead of a switch that fails activation and rolls back.
#
# The baseline is per host, not the previous `latest` tag: a host that missed
# a deploy (offline, held, paused) still runs its older driver.
#
# Exits non-zero when a host needs --boot and the agent could not be told,
# so the job stops before the kick: an update not taken yet is safe, a switch
# across a driver change is not.
#
# Usage: boot-next.sh            (from a checkout of the revision to deploy)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
head=$(git rev-parse HEAD)
status=$(deptui-agent status --json)
failed=0

while read -r watch host rev; do
  [ "$rev" = "$head" ] && continue
  # Only a host shipping an out-of-tree module at this revision can trip
  # over a loaded one; the rest switch, and their old revision is never
  # evaluated.
  if ! new=$("$here/boot-requirement.sh" drivers . "$host"); then
    echo "::warning::$host: could not evaluate its drivers at ${head:0:12}; leaving its deploy mode alone"
    continue
  fi
  case "$new" in null | "[]") continue ;; esac

  # Locked git-crypt files are fine: no secret feeds a driver version.
  git cat-file -e "$rev^{commit}" 2>/dev/null || git fetch -q origin "$rev"
  old=$("$here/boot-requirement.sh" drivers "git+file://$PWD?rev=$rev&shallow=1" "$host") ||
    old="unknown"

  if [ "$old" = "$new" ]; then
    echo "$host: drivers unchanged since ${rev:0:12} ($new); switch"
    continue
  fi
  # An unreadable baseline counts as a move: --boot is the safe side.
  echo "$host: drivers $old -> $new since ${rev:0:12}; its next deploy uses --boot"
  if ! deptui-agent boot-next "$host" --watch "$watch"; then
    echo "::error::$host needs --boot ($old -> $new) and deptui-agent refused boot-next"
    failed=1
  fi
done < <(jq -r '.watches[] | .name as $w | .hosts[]
  | select(.deployed_rev != null)
  | "\($w) \(.name) \(.deployed_rev)"' <<<"$status")

exit "$failed"
