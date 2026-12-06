#!/bin/bash
# setup-homebrew-ssh.sh: switch to Homebrew OpenSSH + a launchd-managed ssh-agent that can load
# PKCS#11 smartcards (YubiKey via libykcs11, others via OpenSC). Idempotent: safe to run repeatedly.
#
# Changes it makes (backups are written as <file>.bak-<timestamp> whenever a file changes):
#   ~/Library/LaunchAgents/com.user.yubikey-ssh-agent.plist   (written)
#   launchd: com.openssh.ssh-agent         -> disabled + unloaded
#   launchd: com.user.yubikey-ssh-agent    -> enabled + (re)loaded
#   ~/.zshrc        -> managed "homebrew-ssh" block (legacy hand-written lines removed)
#   ~/.ssh/config   -> managed "homebrew-ssh" block at the top
#   ~/.config/homebrew-ssh/commands.sh -> symlink to lib/shell/commands.sh (terminal commands)
# Started as 'zsh script' (the old way)? Re-run under bash before any bash-only syntax is parsed.
if [ -z "${BASH_VERSION:-}" ]; then exec /bin/bash "$0" "$@"; fi
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=lib/common.sh
source "$here/lib/common.sh"
# shellcheck source=lib/launchd.sh
source "$here/lib/launchd.sh"
# shellcheck source=lib/dotfiles.sh
source "$here/lib/dotfiles.sh"

check_prereqs() {
  [[ -x $BREW_AGENT ]] || die "$BREW_AGENT not found. Run: brew install openssh"
  [[ -e $PKCS11_LIB ]] || die "$PKCS11_LIB not found. Run: brew install yubico-piv-tool"
  info "Homebrew ssh-agent: $BREW_AGENT"
  info "YubiKey PKCS#11:    $PKCS11_LIB -> $(resolved_path "$PKCS11_LIB")"
  if [[ -e $OPENSC_LIB ]]; then
    info "OpenSC PKCS#11:     $OPENSC_LIB -> $(resolved_path "$OPENSC_LIB")"
  else
    warn "$OPENSC_LIB not found: sc-add (non-YubiKey cards) needs: brew install opensc"
  fi
  if [[ -x $FREERDP ]]; then
    info "FreeRDP:            $FREERDP"
  else
    info "(optional) FreeRDP not installed; sc-ssh-win-rdp needs: brew install freerdp"
  fi
}

write_plist() {
  local tmp
  mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
  tmp=$(mktemp)
  render_template "$TEMPLATES/yubikey-ssh-agent.plist.in" \
    LABEL="$YK_LABEL" REPO_DIR="$REPO_DIR" SOCK="$SOCK" AGENT="$BREW_AGENT" \
    LOG="$LOG" BREW_PREFIX="$BREW_PREFIX" >"$tmp"
  plutil -lint "$tmp" >/dev/null || die "generated plist failed plutil -lint ($tmp)"
  install_if_changed "$PLIST" "$tmp"
  chmod 644 "$PLIST"
}

main() {
  step "1/7 Checking prerequisites"
  check_prereqs
  step "2/7 Writing LaunchAgent $PLIST"
  write_plist
  step "3/7 Disabling Apple's ssh-agent ($APPLE_LABEL)"
  disable_apple_agent
  step "4/7 (Re)starting Homebrew agent ($YK_LABEL)"
  restart_yk_agent
  step "5/7 Updating $ZSHRC"
  update_zshrc
  step "6/7 Updating $SSH_CONFIG"
  update_ssh_config
  step "7/7 Linking terminal commands"
  link_shell_commands
  done_msg "Open a NEW terminal (or run: exec zsh), then: yk-add (YubiKey) and/or sc-add (OpenSC card)"
  echo "Status:"
  bash "$here/status.sh"
}

main "$@"
