#!/usr/bin/env bash
# Prints AGENT_UPDATE=true when this revision changes the deptui-agent package
# on the runner's own host, for $GITHUB_ENV. The self watch then switches this
# host, the agent restarts, and its socket is briefly gone; verify-deploy.sh
# waits through that instead of failing.
#
# Run before the kick: "before" is the binary the running daemon was started
# from, "after" is what this checkout evaluates to (no build). Anything this
# cannot tell prints true -- the cost of a wrong true is patience, not a
# missed failure.
set -uo pipefail

host=$(cat /proc/sys/kernel/hostname)
running=$(systemctl show -p ExecStart --value deptui-agent.service 2>/dev/null \
  | grep -oE '/nix/store/[a-z0-9]{32}-deptui-agent-[^/ ;]+' | head -1)
next=$(nix eval --raw ".#nixosConfigurations.$host.config.services.deptui-agent.package")

if [ -n "$running" ] && [ -n "$next" ] && [ "$running" = "$next" ]; then
  echo "deptui-agent unchanged on $host ($running)" >&2
  echo "AGENT_UPDATE=false"
else
  echo "deptui-agent on $host: running ${running:-unknown}, this revision ${next:-unknown}" >&2
  echo "AGENT_UPDATE=true"
fi
