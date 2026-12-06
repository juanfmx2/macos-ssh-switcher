#!/usr/bin/env bats
# Whole-script runs of setup-homebrew-ssh.sh and use-apple-ssh.sh against fake launchd and a fake HOME.

setup() {
  load helpers
  sandbox_setup
  UID_DOMAIN="gui/$(id -u)"
}

teardown() { sandbox_teardown; }

apple_mode() {
  mark_loaded com.openssh.ssh-agent "not running"
  cp "$FIXTURES/zshrc-legacy" "$HOME/.zshrc"
  cp "$FIXTURES/ssh-config-user" "$HOME/.ssh/config"
  chmod 600 "$HOME/.ssh/config"
}

@test "setup: switches launchd, writes all files, links the commands" {
  apple_mode
  run "$REPO/setup-homebrew-ssh.sh"
  assert_status 0
  local plist="$HOME/Library/LaunchAgents/com.user.yubikey-ssh-agent.plist"
  assert_eq "$(calls | grep '^launchctl' | grep -v print)" "launchctl disable $UID_DOMAIN/com.openssh.ssh-agent
launchctl bootout $UID_DOMAIN/com.openssh.ssh-agent
launchctl enable $UID_DOMAIN/com.user.yubikey-ssh-agent
launchctl bootstrap $UID_DOMAIN $plist"
  [ -S "$HOME/.ssh/yubikey-agent.sock" ]
  [ -f "$plist" ]
  assert_eq "$(stat -f %Lp "$plist")" 644
  assert_file_has "$HOME/.zshrc" "# >>> homebrew-ssh >>>"
  assert_eq "$(head -c 22 "$HOME/.ssh/config")" "# >>> homebrew-ssh >>>"
  assert_eq "$(readlink "$HOME/.config/homebrew-ssh/commands.sh")" "$REPO/lib/shell/commands.sh"
  assert_output_has "HOMEBREW OpenSSH + YubiKey agent"
}

@test "setup: second run rewrites nothing and still reports HOMEBREW" {
  apple_mode
  "$REPO/setup-homebrew-ssh.sh" >/dev/null
  local before
  before=$(home_fingerprint | grep -v 'yubikey-agent.sock')
  run "$REPO/setup-homebrew-ssh.sh"
  assert_status 0
  assert_eq "$(echo "$output" | grep -c 'already up to date')" 3
  assert_output_has "already links to"
  assert_eq "$(home_fingerprint | grep -v 'yubikey-agent.sock')" "$before"
  assert_output_has "HOMEBREW OpenSSH + YubiKey agent"
}

@test "setup: stops with a hint when Homebrew OpenSSH is missing" {
  rm "$BREW_PREFIX/bin/ssh-agent"
  run "$REPO/setup-homebrew-ssh.sh"
  assert_status 1
  assert_output_has "brew install openssh"
  assert_eq "$(calls)" ""
}

@test "setup: OpenSC missing is only a warning" {
  apple_mode
  rm "$BREW_PREFIX/lib/opensc-pkcs11.so"
  run "$REPO/setup-homebrew-ssh.sh"
  assert_status 0
  assert_output_has "brew install opensc"
}

@test "use-apple: back to Apple mode without touching any dotfile" {
  apple_mode
  "$REPO/setup-homebrew-ssh.sh" >/dev/null
  local before
  before=$(home_fingerprint | grep -v 'yubikey-agent.sock')
  : >"$STUB_STATE/calls"
  run "$REPO/use-apple-ssh.sh"
  assert_status 0
  [ ! -e "$HOME/.ssh/yubikey-agent.sock" ]
  assert_eq "$(home_fingerprint)" "$before"
  assert_eq "$(calls | grep '^launchctl' | grep -v print)" "launchctl bootout $UID_DOMAIN/com.user.yubikey-ssh-agent
launchctl disable $UID_DOMAIN/com.user.yubikey-ssh-agent
launchctl enable $UID_DOMAIN/com.openssh.ssh-agent
launchctl bootstrap $UID_DOMAIN /System/Library/LaunchAgents/com.openssh.ssh-agent.plist"
  assert_output_has "APPLE SSH"
}

@test "use-apple: loads Apple's agent if it is not loaded" {
  mark_loaded com.user.yubikey-ssh-agent running
  agent_socket
  mark_disabled com.openssh.ssh-agent
  run "$REPO/use-apple-ssh.sh"
  assert_status 0
  run calls
  assert_output_has "launchctl bootstrap $UID_DOMAIN /System/Library/LaunchAgents/com.openssh.ssh-agent.plist"
}
