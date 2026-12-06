#!/usr/bin/env bats
# lib/shell/commands.sh: every case runs in bash AND zsh (it's sourced by ~/.zshrc).

setup() {
  load helpers
  sandbox_setup
}

teardown() { sandbox_teardown; }

@test "sc-ssh-jump rejects bad arguments" {
  local sh args
  for sh in bash zsh; do
    for args in "" "j 1" "j abc h:22" "j 0 h:22" "j 70000 h:22" "j 08 h:22" "j 2222 h" "j 2222 :22" "j 2222 h:0"; do
      # shellcheck disable=SC2086 # split on purpose
      run in_shell "$sh" sc-ssh-jump $args
      assert_status 2
      assert_output_has "usage: sc-ssh-jump"
    done
  done
  assert_eq "$(calls)" ""
}

@test "sc-ssh-win-rdp needs three arguments" {
  local sh
  for sh in bash zsh; do
    run in_shell "$sh" sc-ssh-win-rdp j 2222
    assert_status 2
    assert_output_has "usage: sc-ssh-win-rdp"
  done
}

@test "sc-ssh-jump reuses an existing listener without touching the card" {
  local sh
  for sh in bash zsh; do
    STUB_LISTEN_PORTS=2222 run in_shell "$sh" sc-ssh-jump jump@gw.example 2222 host.example:3389
    assert_status 0
    assert_output_has "already listening, reusing it"
  done
  assert_eq "$(calls)" ""
}

@test "sc-ssh-jump refuses to run without the Homebrew agent socket" {
  local sh
  for sh in bash zsh; do
    run in_shell "$sh" sc-ssh-jump jump@gw.example 2222 host.example:3389
    assert_status 1
    assert_output_has "Homebrew ssh-agent is not running"
  done
  assert_eq "$(calls)" ""
}

@test "sc-ssh-jump loads the card, opens the tunnel, then releases the card" {
  local sh lib="/opt/homebrew/lib/opensc-pkcs11.so"
  agent_socket
  for sh in bash zsh; do
    : >"$STUB_STATE/calls"
    run in_shell "$sh" sc-ssh-jump jump@gw.example 2222 host.example:3390
    assert_status 0
    assert_output_has "localhost:2222 -> host.example:3390 via jump@gw.example"
    assert_eq "$(calls)" "ssh-add -e $lib
ssh-add -s $lib
ssh -f -n -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -L 2222:host.example:3390 jump@gw.example
ssh-add -e $lib"
  done
}

@test "sc-ssh-jump releases the card and fails when ssh fails" {
  local sh
  agent_socket
  for sh in bash zsh; do
    : >"$STUB_STATE/calls"
    STUB_SSH_RC=255 run in_shell "$sh" sc-ssh-jump jump@gw.example 2222 host.example:3389
    assert_status 1
    assert_output_has "could not open the tunnel"
    assert_eq "$(calls | tail -n 1)" "ssh-add -e /opt/homebrew/lib/opensc-pkcs11.so"
  done
}

@test "sc-ssh-win-rdp defaults the RDP port and passes extra options to FreeRDP" {
  local sh
  agent_socket
  for sh in bash zsh; do
    : >"$STUB_STATE/calls"
    run in_shell "$sh" sc-ssh-win-rdp jump@gw.example 2222 host.example /f
    assert_status 0
    assert_output_has "-> host.example:3389"
    assert_eq "$(calls | tail -n 1)" \
      "sdl-freerdp /v:localhost:2222 /u: /p: /sec:tls /cert:tofu /smartcard +dynamic-resolution /f"
  done
}

@test "sc-ssh-win-rdp does not start FreeRDP when the tunnel fails" {
  local sh
  agent_socket
  for sh in bash zsh; do
    : >"$STUB_STATE/calls"
    STUB_SSH_RC=255 run in_shell "$sh" sc-ssh-win-rdp jump@gw.example 2222 host.example
    assert_status 1
    run calls
    assert_output_lacks "sdl-freerdp"
  done
}

@test "sc-ssh-win-rdp explains how to install FreeRDP when it is missing" {
  local sh
  for sh in bash zsh; do
    PATH="/usr/bin:/bin" run in_shell "$sh" sc-ssh-win-rdp jump@gw.example 2222 host.example
    assert_status 1
    assert_output_has "brew install freerdp"
  done
}

@test "yk-add and sc-add remove the provider before adding it" {
  local sh
  for sh in bash zsh; do
    : >"$STUB_STATE/calls"
    PKCS11_LIB=/x/yk.dylib OPENSC_LIB=/x/sc.so run in_shell "$sh" yk-add
    assert_status 0
    PKCS11_LIB=/x/yk.dylib OPENSC_LIB=/x/sc.so run in_shell "$sh" sc-add
    assert_eq "$(calls)" "ssh-add -e /x/yk.dylib
ssh-add -s /x/yk.dylib
ssh-add -e /x/sc.so
ssh-add -s /x/sc.so"
  done
}

@test "zsh: an old alias with the same name does not break sourcing" {
  run zsh -f -c 'alias sc-add="echo old"; source "$1"; whence -w sc-add sc-ssh-jump' _ "$REPO/lib/shell/commands.sh"
  assert_status 0
  assert_output_has "sc-ssh-jump: function"
}
