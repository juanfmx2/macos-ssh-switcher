#!/bin/bash
# use-apple-ssh.sh: switch back to Apple's built-in SSH (/usr/bin/ssh + Apple's ssh-agent).
# Undo with: ./setup-homebrew-ssh.sh
#
# Changes it makes:
#   launchd: com.user.yubikey-ssh-agent  -> unloaded + disabled (plist file is KEPT)
#   ~/.ssh/yubikey-agent.sock            -> removed, which turns off the conditional
#                                           blocks in ~/.zshrc and ~/.ssh/config
#   launchd: com.openssh.ssh-agent       -> enabled + loaded
# It does NOT edit ~/.zshrc or ~/.ssh/config, and does NOT uninstall Homebrew openssh.
# Started as 'zsh script' (the old way)? Re-run under bash before any bash-only syntax is parsed.
if [ -z "${BASH_VERSION:-}" ]; then exec /bin/bash "$0" "$@"; fi
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=lib/common.sh
source "$here/lib/common.sh"
# shellcheck source=lib/launchd.sh
source "$here/lib/launchd.sh"

main() {
  step "1/3 Stopping and disabling the Homebrew agent ($YK_LABEL)"
  stop_yk_agent
  step "2/3 Removing $SOCK"
  rm -f "$SOCK"
  info "removed: new shells will no longer use Homebrew ssh / this socket"
  step "3/3 Enabling Apple's ssh-agent ($APPLE_LABEL)"
  enable_apple_agent
  done_msg "Apple SSH is active for NEW terminals."
  echo "Already-open terminals still have the old PATH/SSH_AUTH_SOCK: close them, or better, restart the Mac."
  echo "Status:"
  bash "$here/status.sh"
}

main "$@"
