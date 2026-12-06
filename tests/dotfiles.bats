#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2088 # assertions match literal dotfile text ($PATH, ~)
# lib/dotfiles.sh: managed blocks in ~/.zshrc and ~/.ssh/config, and the commands symlink.

setup() {
  load helpers
  sandbox_setup
  load_libs
}

teardown() { sandbox_teardown; }

@test "zshrc: legacy lines go (exact match only), user lines stay, block is appended" {
  cp "$FIXTURES/zshrc-legacy" "$ZSHRC"
  run update_zshrc
  assert_status 0
  assert_output_has "updated $ZSHRC"
  assert_file_has "$ZSHRC" "export EDITOR=vim"
  assert_file_has "$ZSHRC" "alias ll='ls -l'"
  assert_file_has "$ZSHRC" 'export PATH="/opt/homebrew/opt/openssh/bin:$PATH:/extra"'
  assert_file_lacks "$ZSHRC" "# use homebrew openssh"
  assert_file_lacks "$ZSHRC" 'export PKCS11_LIB="/opt/homebrew/lib/libykcs11.dylib"'
  # The fixture has this legacy line with trailing spaces: it must still count as an exact match.
  assert_eq "$(grep -c -x 'export PATH="/opt/homebrew/opt/openssh/bin:$PATH"[[:space:]]*' "$ZSHRC")" 0
  assert_eq "$(grep -c '^# >>> homebrew-ssh >>>' "$ZSHRC")" 1
  assert_file_has "$ZSHRC" 'source "$HOME/.config/homebrew-ssh/commands.sh"'
  assert_file_has "$ZSHRC" "export OPENSC_LIB=\"$BREW_PREFIX/lib/opensc-pkcs11.so\""
  [ -f "$ZSHRC.bak-$STAMP" ]
}

@test "zshrc: an old managed block is replaced, text after it is kept" {
  cp "$FIXTURES/zshrc-old-block" "$ZSHRC"
  run update_zshrc
  assert_status 0
  assert_file_lacks "$ZSHRC" "hp-add"
  assert_file_lacks "$ZSHRC" "~/fix-ssh"
  assert_file_has "$ZSHRC" "export AFTER=1"
  assert_eq "$(grep -c '^# >>> homebrew-ssh >>>' "$ZSHRC")" 1
  assert_eq "$(tail -n 1 "$ZSHRC")" "# <<< homebrew-ssh <<<"
}

@test "zshrc: second run changes nothing" {
  cp "$FIXTURES/zshrc-legacy" "$ZSHRC"
  update_zshrc >/dev/null
  local before
  before=$(home_fingerprint)
  run update_zshrc
  assert_output_has "already up to date"
  assert_eq "$(home_fingerprint)" "$before"
}

@test "zshrc: missing file is created with just the block" {
  run update_zshrc
  assert_status 0
  assert_eq "$(sed -n 2p "$ZSHRC")" "$(sed -n 1p "$TEMPLATES/zshrc-block.in" | sed "s|@REPO_DIR@|$(display_path "$REPO_DIR")|")"
}

@test "ssh config: created with mode 600 and only the block" {
  run update_ssh_config
  assert_status 0
  assert_eq "$(stat -f %Lp "$SSH_CONFIG")" 600
  assert_eq "$(stat -f %Lp "$HOME/.ssh")" 700
  assert_eq "$(sed -n 4p "$SSH_CONFIG")" 'Match exec "test -S ~/.ssh/yubikey-agent.sock"'
  assert_eq "$(tail -n 1 "$SSH_CONFIG")" "# <<< homebrew-ssh <<<"
}

@test "ssh config: block goes on top, user config kept below after one blank line" {
  cp "$FIXTURES/ssh-config-user" "$SSH_CONFIG"
  chmod 600 "$SSH_CONFIG"
  run update_ssh_config
  assert_status 0
  assert_eq "$(head -n 1 "$SSH_CONFIG" | cut -c1-22)" "# >>> homebrew-ssh >>>"
  assert_eq "$(sed -n '/^# <<< homebrew-ssh <<</,$p' "$SSH_CONFIG" | sed -n 2,3p)" "
Host work"
  assert_file_has "$SSH_CONFIG" "HostName work.example.com"
}

@test "ssh config: the old unconditional Host * config is replaced" {
  cp "$FIXTURES/ssh-config-legacy" "$SSH_CONFIG"
  run update_ssh_config
  assert_output_has "replacing the old unconditional"
  assert_file_lacks "$SSH_CONFIG" "Host *"
}

@test "ssh config: warns about an unconditional IdentityAgent it must not delete" {
  cp "$FIXTURES/ssh-config-unconditional" "$SSH_CONFIG"
  run update_ssh_config
  assert_output_has "WARNING"
  assert_file_has "$SSH_CONFIG" "ServerAliveInterval 30"
}

@test "ssh config: second run changes nothing" {
  cp "$FIXTURES/ssh-config-user" "$SSH_CONFIG"
  update_ssh_config >/dev/null
  local before
  before=$(home_fingerprint)
  run update_ssh_config
  assert_output_has "already up to date"
  assert_eq "$(home_fingerprint)" "$before"
}

@test "ssh config: a symlinked config stays a symlink and its target is updated" {
  mkdir -p "$HOME/dotfiles"
  cp "$FIXTURES/ssh-config-user" "$HOME/dotfiles/ssh_config"
  chmod 600 "$HOME/dotfiles/ssh_config"
  ln -s ../dotfiles/ssh_config "$SSH_CONFIG"
  run update_ssh_config
  assert_status 0
  [ -L "$SSH_CONFIG" ]
  assert_file_has "$HOME/dotfiles/ssh_config" "Match exec"
}

@test "commands link: created, then left alone on rerun" {
  run link_shell_commands
  assert_status 0
  assert_eq "$(readlink "$COMMANDS_LINK")" "$REPO/lib/shell/commands.sh"
  run link_shell_commands
  assert_output_has "already links to"
}

@test "commands link: a stale link is repointed" {
  mkdir -p "$(dirname "$COMMANDS_LINK")"
  ln -s /nonexistent/commands.sh "$COMMANDS_LINK"
  run link_shell_commands
  assert_status 0
  assert_eq "$(readlink "$COMMANDS_LINK")" "$REPO/lib/shell/commands.sh"
}

@test "commands link: a regular file there is never overwritten" {
  mkdir -p "$(dirname "$COMMANDS_LINK")"
  echo "mine" >"$COMMANDS_LINK"
  run link_shell_commands
  assert_status 1
  assert_output_has "is not a symlink"
  assert_eq "$(cat "$COMMANDS_LINK")" "mine"
}
