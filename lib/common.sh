# shellcheck shell=bash
# shellcheck disable=SC2034 # constants are used by the scripts that source this file
# common.sh: constants and helpers shared by the entry scripts. Source it; don't run it.
# bash 3.2 compatible (macOS /bin/bash).

REPO_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TEMPLATES="$REPO_DIR/lib/templates"

# BREW_PREFIX is overridable so tests can point at a fake Homebrew tree.
BREW_PREFIX=${BREW_PREFIX:-/opt/homebrew}
BREW_AGENT="$BREW_PREFIX/bin/ssh-agent"
BREW_SSH_ADD="$BREW_PREFIX/bin/ssh-add"
PKCS11_LIB="$BREW_PREFIX/lib/libykcs11.dylib"
OPENSC_LIB="$BREW_PREFIX/lib/opensc-pkcs11.so"
FREERDP="$BREW_PREFIX/bin/sdl-freerdp"

DOMAIN="gui/$(id -u)"
YK_LABEL="com.user.yubikey-ssh-agent"
APPLE_LABEL="com.openssh.ssh-agent"
APPLE_PLIST="/System/Library/LaunchAgents/$APPLE_LABEL.plist"

PLIST="$HOME/Library/LaunchAgents/$YK_LABEL.plist"
SOCK="$HOME/.ssh/yubikey-agent.sock"
LOG="$HOME/Library/Logs/yubikey-ssh-agent.log"
ZSHRC="$HOME/.zshrc"
SSH_CONFIG="$HOME/.ssh/config"
COMMANDS_LINK="$HOME/.config/homebrew-ssh/commands.sh"
COMMANDS_SRC="$REPO_DIR/lib/shell/commands.sh"

STAMP=$(date +%Y%m%d-%H%M%S)

if [[ -t 1 ]]; then
  C_CYAN=$'\033[36m' C_YELLOW=$'\033[33m' C_RED=$'\033[31m' C_GREEN=$'\033[32m' C_OFF=$'\033[0m'
else
  C_CYAN='' C_YELLOW='' C_RED='' C_GREEN='' C_OFF=''
fi

step() { printf '\n%s==>%s %s\n' "$C_CYAN" "$C_OFF" "$1"; }
info() { printf '    %s\n' "$1"; }
warn() { printf '    %sWARNING:%s %s\n' "$C_YELLOW" "$C_OFF" "$1"; }
done_msg() { printf '\n%sDone.%s %s\n' "$C_GREEN" "$C_OFF" "$1"; }
die() {
  printf '%sERROR:%s %s\n' "$C_RED" "$C_OFF" "$1" >&2
  exit 1
}

# $HOME/... -> ~/... for messages and comments.
display_path() {
  # shellcheck disable=SC2088 # a literal ~ is the point
  case $1 in
    "$HOME"/*) printf '~/%s\n' "${1#"$HOME"/}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# Follow symlinks to the real file (for messages only).
resolved_path() { readlink -f "$1" 2>/dev/null || printf '%s\n' "$1"; }

# Replace $1 with the content of temp file $2 only if different; back up first.
# 'cat >' keeps the target's permissions and follows symlinks (~/.ssh/config must stay 600).
install_if_changed() {
  local target=$1 new=$2
  if [[ -f $target ]] && cmp -s "$target" "$new"; then
    info "$target already up to date"
    rm -f "$new"
    return 0
  fi
  if [[ -e $target ]]; then
    cp -p "$target" "$target.bak-$STAMP"
    info "backup: $target.bak-$STAMP"
  fi
  cat "$new" >"$target"
  rm -f "$new"
  info "updated $target"
}

# render_template FILE NAME=value...: print FILE with every @NAME@ replaced by value.
# Fails if any @UPPER_CASE@ token is left over.
render_template() {
  local tpl=$1 kv name val out
  shift
  local args=(-e 's/^//')
  for kv in "$@"; do
    name=${kv%%=*}
    val=$(printf '%s' "${kv#*=}" | sed -e 's/[\\&|]/\\&/g')
    args+=(-e "s|@${name}@|${val}|g")
  done
  out=$(sed "${args[@]}" "$tpl") || return 1
  if printf '%s\n' "$out" | grep -Eq '@[A-Z_]+@'; then
    printf 'render_template: unreplaced token in %s\n' "$tpl" >&2
    return 1
  fi
  printf '%s\n' "$out"
}
