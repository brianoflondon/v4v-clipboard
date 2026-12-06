#!/bin/zsh
# Watch V4V Clipboard's own log lines while you reproduce a problem.
#   ./scripts/logs.sh              stream live (Ctrl-C to stop)
#   ./scripts/logs.sh last 10m    print the last 10 minutes instead
set -euo pipefail

SUBSYSTEM="com.bol.v4vclipboard"

if [[ "${1:-}" == "last" ]]; then
  log show --predicate "subsystem == \"${SUBSYSTEM}\"" --last "${2:-10m}" --style compact
else
  log stream --level debug --predicate "subsystem == \"${SUBSYSTEM}\"" --style compact
fi
