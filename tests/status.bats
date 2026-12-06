#!/usr/bin/env bats
# status.sh must report the mode correctly and never change anything.

setup() {
  load helpers
  sandbox_setup
}

teardown() { sandbox_teardown; }

# Run status.sh and prove it was read-only: HOME unchanged, launchctl only asked to print.
run_status() {
  local before
  before=$(home_fingerprint)
  run "$REPO/status.sh"
  assert_eq "$(home_fingerprint)" "$before"
  local verbs
  verbs=$(calls | awk '$1 == "launchctl" { print $2 }' | sort -u | tr '\n' ' ')
  case $verbs in
    "" | "print " | "print print-disabled " | "print-disabled ") ;;
    *) fail "status.sh called launchctl verbs: $verbs" ;;
  esac
}

@test "HOMEBREW mode: agent running, socket present, Apple agent disabled" {
  mark_loaded com.user.yubikey-ssh-agent running
  mark_disabled com.openssh.ssh-agent
  agent_socket
  STUB_SSH_ADD_L_RC=0 STUB_SSH_ADD_L_OUT="256 SHA256:abc card (ECDSA)" run_status
  assert_output_has "HOMEBREW OpenSSH + YubiKey agent"
  assert_output_has "agent reachable, has keys"
  assert_output_has "256 SHA256:abc card (ECDSA)"
}

@test "APPLE mode: our agent unloaded, no socket, Apple agent enabled" {
  mark_loaded com.openssh.ssh-agent "not running"
  run_status
  assert_output_has "APPLE SSH (/usr/bin/ssh + Apple ssh-agent)"
  assert_output_has "(skipped: socket missing)"
}

@test "MIXED mode: socket present but agent not loaded" {
  agent_socket
  run_status
  assert_output_has "MIXED / INCONSISTENT"
  assert_output_has "CANNOT CONNECT" || assert_output_has "no keys yet"
}

@test "older macOS print-disabled format (=> true) counts as disabled" {
  mark_loaded com.user.yubikey-ssh-agent running
  agent_socket
  # shellcheck source=../lib/common.sh
  source "$REPO/lib/common.sh"
  # shellcheck source=../lib/launchd.sh
  source "$REPO/lib/launchd.sh"
  launchctl() { printf 'disabled services = {\n\t"com.openssh.ssh-agent" => true\n}\n'; }
  is_disabled com.openssh.ssh-agent
  if is_disabled com.user.yubikey-ssh-agent; then fail "wrongly disabled"; fi
}

@test "reports a missing or broken commands link" {
  run_status
  assert_output_has "commands.sh MISSING"
  mkdir -p "$HOME/.config/homebrew-ssh"
  ln -s /nonexistent "$HOME/.config/homebrew-ssh/commands.sh"
  run_status
  assert_output_has "is BROKEN"
}

@test "still works when started the old way, with zsh" {
  mark_loaded com.openssh.ssh-agent "not running"
  run zsh "$REPO/status.sh"
  assert_status 0
  assert_output_has "APPLE SSH (/usr/bin/ssh + Apple ssh-agent)"
}
