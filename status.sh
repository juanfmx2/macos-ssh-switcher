#!/bin/bash
# status.sh: READ-ONLY report of which SSH setup is active.
# Changes nothing. Safe to run any time (e.g. right after a reboot).
# Started as 'zsh script' (the old way)? Re-run under bash before any bash-only syntax is parsed.
if [ -z "${BASH_VERSION:-}" ]; then exec /bin/bash "$0" "$@"; fi
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=lib/common.sh
source "$here/lib/common.sh"
# shellcheck source=lib/launchd.sh
source "$here/lib/launchd.sh"
# shellcheck source=lib/report.sh
source "$here/lib/report.sh"

report_mode
report_launchd
report_processes
report_shells
report_commands_link
report_agent_keys
report_files
