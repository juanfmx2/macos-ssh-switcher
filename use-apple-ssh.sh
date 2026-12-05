#!/bin/zsh
# use-apple-ssh.sh — switch back to Apple's built-in SSH (/usr/bin/ssh + Apple's ssh-agent).
# Undo with: ./setup-homebrew-ssh.sh
#
# Changes it makes:
#   launchd: com.user.yubikey-ssh-agent  -> unloaded + disabled (plist file is KEPT)
#   ~/.ssh/yubikey-agent.sock            -> removed, which turns off the conditional
#                                           blocks in ~/.zshrc and ~/.ssh/config
#   launchd: com.openssh.ssh-agent       -> enabled + loaded
# It does NOT edit ~/.zshrc or ~/.ssh/config, and does NOT uninstall Homebrew openssh.
set -euo pipefail

script_dir=${0:A:h}
uid=$(id -u)
domain="gui/$uid"
yk_label="com.user.yubikey-ssh-agent"
apple_label="com.openssh.ssh-agent"
apple_plist="/System/Library/LaunchAgents/$apple_label.plist"
sock="$HOME/.ssh/yubikey-agent.sock"

step() { print -P "\n%F{cyan}==>%f $1"; }
info() { print -- "    $1"; }
warn() { print -P "    %F{yellow}WARNING:%f $1"; }

# ---------------------------------------------------------------------------
step "1/3 Stopping and disabling the Homebrew agent ($yk_label)"
if launchctl print "$domain/$yk_label" >/dev/null 2>&1; then
  launchctl bootout "$domain/$yk_label" 2>/dev/null || true
  for i in {1..20}; do launchctl print "$domain/$yk_label" >/dev/null 2>&1 || break; sleep 0.25; done
  info "stopped (any keys/cards it held are dropped)"
else
  info "was not loaded"
fi
launchctl disable "$domain/$yk_label"
info "disabled: it will not start at next login"

# ---------------------------------------------------------------------------
step "2/3 Removing $sock"
rm -f "$sock"
info "removed: new shells will no longer use Homebrew ssh / this socket"

# ---------------------------------------------------------------------------
step "3/3 Enabling Apple's ssh-agent ($apple_label)"
launchctl enable "$domain/$apple_label"
info "enabled"
if launchctl print "$domain/$apple_label" >/dev/null 2>&1; then
  info "already loaded"
elif launchctl bootstrap "$domain" "$apple_plist" 2>/dev/null; then
  info "loaded (socket-activated: it starts on first use)"
else
  warn "could not load it right now; it will load at next login (reboot recommended)"
fi

# ---------------------------------------------------------------------------
print -P "\n%F{green}Done.%f Apple SSH is active for NEW terminals."
print "Already-open terminals still have the old PATH/SSH_AUTH_SOCK: close them, or better, restart the Mac."
print "Status:"
zsh "$script_dir/status.sh"
