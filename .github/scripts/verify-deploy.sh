#!/usr/bin/env bash
# Reports whether the commit CI just published actually reached every host.
#
# The agent is the source of truth. `deptui-agent status --json` carries the
# revision each host last deployed, so this needs neither ssh to the fleet
# nor a secret: the control socket the kick already uses is enough (socket
# access comes from github-runner.extraGroups on ryzn-server).
#
# A kick only queues a poll, so this cannot watch for a run to appear and
# then end -- it would race and report the previous revision. It waits on the
# per-host state instead: a host is settled once it has deployed this
# revision, or reached a state that will not change without a human (failed
# or held at this revision, paused).
#
# A host whose deploy failed fails the job: the agent only records `failed`
# when the deploy itself broke, and on activation that means deploy-rs rolled
# the host back. Held, paused, offline and not-yet-reached hosts stay
# warnings -- nothing broke, and a later kick or approval clears them.
#
# Usage: verify-deploy.sh [rev]        # default: $GITHUB_SHA
#   VERIFY_TIMEOUT   seconds to wait for stragglers (default 900)
#   VERIFY_INTERVAL  seconds between polls (default 15)
set -euo pipefail

rev="${1:-${GITHUB_SHA:?no revision given and GITHUB_SHA is unset}}"
timeout="${VERIFY_TIMEOUT:-900}"
interval="${VERIFY_INTERVAL:-15}"
short="${rev:0:12}"

# Hosts that have neither taken this revision nor parked at it. Paused hosts
# are excluded deliberately: a pause is a human saying "not this one".
# Offline counts as parked too -- the agent re-probes it on its own schedule,
# which is far longer than this job should hold a runner for.
unsettled() {
  jq --arg rev "$rev" '
    [ .watches[].hosts[]
      | select(.paused | not)
      | select(.deployed_rev != $rev)
      | select(.failed_rev != $rev)
      | select(.held_rev != $rev)
      | select(.offline_rev != $rev)
    ] | length' <<<"$1"
}

deadline=$(( $(date +%s) + timeout ))
while :; do
  # An agent that is updating itself restarts mid-run and its socket is gone
  # for a moment (agent-update.sh sets AGENT_UPDATE). Any other failure to
  # answer is real.
  if ! status=$(deptui-agent status --json); then
    if [ "${AGENT_UPDATE:-false}" = true ] && [ "$(date +%s)" -lt "$deadline" ]; then
      echo "deptui-agent not answering; it is restarting for its own update, waiting"
      sleep "$interval"
      continue
    fi
    echo "::error::deptui-agent did not answer$([ "${AGENT_UPDATE:-false}" = true ] && echo " within ${timeout}s of its update")"
    exit 1
  fi
  [ "$(unsettled "$status")" -eq 0 ] && break
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "::warning::hosts still working ${timeout}s after the kick; reporting what has landed"
    break
  fi
  sleep "$interval"
done

# One row per (watch, host). `offline_rev` is reported before the catch-all
# because an unreachable host is the common benign case and says so; the
# catch-all is for a host the agent simply has not got to yet.
rows=$(jq -r --arg rev "$rev" '
  .watches[] as $w
  | $w.hosts[]
  | [ .name,
      $w.name,
      ( if .deployed_rev == $rev then "switched"
        elif .paused then "paused"
        elif .failed_rev == $rev then "failed"
        elif .held_rev == $rev then "held"
        elif .offline_rev == $rev then "offline"
        else "no result" end ),
      ( if .deployed_rev == $rev then ""
        elif .paused then "deploys paused for this host"
        elif .failed_rev == $rev then (.failed_message // "no message")
        elif .held_rev == $rev then "approve to let the next round deploy it"
        elif .offline_rev == $rev then
          ( "unreachable"
            + (if .offline_denied then " (connection refused)" else "" end)
            + "; retried automatically when it answers" )
        else "last deployed " + ((.deployed_rev // "never")[0:12]) end )
    ] | @tsv' <<<"$status")

behind=""
failed=""
{
  echo "## Did the fleet take \`$short\`?"
  echo ""
  echo "| Host | Watch | State | Detail |"
  echo "|---|---|---|---|"
  # A brace group and a here-string, not a pipe, so the lists survive the loop.
  while IFS=$'\t' read -r host watch state detail; do
    case "$state" in
      switched) icon="✅" ;;
      failed) icon="❌"; failed+="${failed:+, }$host" ;;
      *) icon="⚠️"; behind+="${behind:+, }$host ($state)" ;;
    esac
    echo "| \`$host\` | \`$watch\` | $icon $state | $detail |"
  done <<<"$rows"
  echo ""
} >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"

[ -z "$behind" ] || echo "::warning::did not take ${short}: ${behind}"
if [ -n "$failed" ]; then
  echo "::error::deploy of ${short} failed on: ${failed}"
  exit 1
fi
[ -n "$behind" ] || echo "every host is on ${short}"
