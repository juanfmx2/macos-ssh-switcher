#!/usr/bin/env bats
# The ssh_config block, checked with the REAL ssh clients (ssh -G only prints the resolved config;
# it never connects). Apple's /usr/bin/ssh and Homebrew's must both pick the agent only while the
# socket exists.

setup() {
  load helpers
  sandbox_setup
  load_libs
  sock="$SANDBOX/agent.sock"
  cfg="$SANDBOX/ssh_config"
  render_block ssh-config-block.in | sed "s|~/.ssh/yubikey-agent.sock|$sock|g" >"$cfg"
}

teardown() { sandbox_teardown; }

identity_agent() { "$1" -F "$cfg" -G example.com 2>/dev/null | awk 'tolower($1) == "identityagent" { print $2 }'; }

check_client() {
  local ssh=$1
  "$STUBS/make-socket" "$sock"
  assert_eq "$(identity_agent "$ssh")" "$sock"
  rm -f "$sock"
  local got
  got=$(identity_agent "$ssh")
  [ "$got" != "$sock" ] || fail "$ssh still uses the agent socket after it was removed"
}

@test "Apple ssh uses the agent only while the socket exists" {
  [ -x /usr/bin/ssh ] || skip "no /usr/bin/ssh"
  check_client /usr/bin/ssh
}

@test "Homebrew ssh uses the agent only while the socket exists" {
  local brew_ssh=/opt/homebrew/bin/ssh
  [ -x "$brew_ssh" ] || skip "Homebrew openssh not installed"
  check_client "$brew_ssh"
}
