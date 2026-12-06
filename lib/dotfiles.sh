# shellcheck shell=bash
# dotfiles.sh: the managed "homebrew-ssh" blocks in ~/.zshrc and ~/.ssh/config, and the commands symlink.
# Needs common.sh. Only text between the markers is ours, plus an exact-match list of legacy lines;
# never delete user lines by pattern.

BLOCK_START='# >>> homebrew-ssh >>>'
BLOCK_END='# <<< homebrew-ssh <<<'

# Print FILE without the managed block and without lines (trailing whitespace ignored) listed in
# LEGACY_FILE; trailing blank lines are dropped.
strip_zshrc() {
  local file=$1 legacy_file=$2
  awk -v start="$BLOCK_START" -v end="$BLOCK_END" '
    NR == FNR { legacy[$0] = 1; next }
    index($0, start) == 1 { skip = 1; next }
    index($0, end) == 1 { skip = 0; next }
    skip { next }
    { l = $0; sub(/[ \t]+$/, "", l); if (l in legacy) next; buf[++n] = $0 }
    END { while (n > 0 && buf[n] ~ /^[ \t]*$/) n--; for (i = 1; i <= n; i++) print buf[i] }
  ' "$legacy_file" "$file"
}

# Print FILE without the managed block.
strip_block() {
  awk -v start="$BLOCK_START" -v end="$BLOCK_END" '
    index($0, start) == 1 { s = 1; next }
    index($0, end) == 1 { s = 0; next }
    !s
  ' "$1"
}

render_block() {
  render_template "$TEMPLATES/$1" REPO_DIR="$(display_path "$REPO_DIR")" BREW_PREFIX="$BREW_PREFIX"
}

update_zshrc() {
  local tmp
  tmp=$(mktemp)
  touch "$ZSHRC"
  strip_zshrc "$ZSHRC" "$TEMPLATES/legacy-zshrc-lines.txt" >"$tmp"
  {
    printf '\n'
    render_block zshrc-block.in
  } >>"$tmp"
  install_if_changed "$ZSHRC" "$tmp"
}

# True if the text on stdin is exactly the old unconditional "Host * / IdentityAgent" config.
is_legacy_ssh_config() {
  local norm
  norm=$(sed -E -e 's/[[:space:]]+$//' -e 's/^[[:space:]]+//' -e '/^$/d')
  [[ $norm == $'Host *\nIdentityAgent ~/.ssh/yubikey-agent.sock' ]]
}

# The block goes at the TOP: in ssh_config the first value found wins.
update_ssh_config() {
  local tmp rest block
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  if [[ ! -f $SSH_CONFIG ]]; then
    touch "$SSH_CONFIG"
    chmod 600 "$SSH_CONFIG"
  fi
  block=$(render_block ssh-config-block.in)
  rest=$(strip_block "$SSH_CONFIG")
  if printf '%s\n' "$rest" | is_legacy_ssh_config; then
    info "replacing the old unconditional 'Host * / IdentityAgent' config"
    rest=""
  fi
  rest=$(printf '%s\n' "$rest" | sed '/./,$!d') # drop leading blank lines
  tmp=$(mktemp)
  {
    printf '%s\n' "$block"
    if [[ -n $rest ]]; then printf '\n%s\n' "$rest"; fi
  } >"$tmp"
  install_if_changed "$SSH_CONFIG" "$tmp"
  chmod 600 "$SSH_CONFIG"
  warn_unconditional_agent "$rest"
}

warn_unconditional_agent() {
  if printf '%s\n' "$1" | grep -Eqi '^[[:space:]]*identityagent[[:space:]]+~/.ssh/yubikey-agent.sock'; then
    warn "$SSH_CONFIG still has an unconditional 'IdentityAgent ~/.ssh/yubikey-agent.sock' outside the managed block."
    warn "Remove it, or use-apple-ssh.sh mode will point ssh at a dead socket."
  fi
}

# ~/.config/homebrew-ssh/commands.sh -> <repo>/lib/shell/commands.sh, so ~/.zshrc picks up repo edits live.
link_shell_commands() {
  mkdir -p "$(dirname "$COMMANDS_LINK")"
  if [[ -L $COMMANDS_LINK && $(readlink "$COMMANDS_LINK") == "$COMMANDS_SRC" ]]; then
    info "$COMMANDS_LINK already links to $COMMANDS_SRC"
    return 0
  fi
  if [[ -e $COMMANDS_LINK && ! -L $COMMANDS_LINK ]]; then
    die "$COMMANDS_LINK exists and is not a symlink: move it away, then rerun"
  fi
  ln -sfn "$COMMANDS_SRC" "$COMMANDS_LINK"
  info "linked $COMMANDS_LINK -> $COMMANDS_SRC"
}
