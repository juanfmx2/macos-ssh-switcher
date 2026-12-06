# shellcheck shell=bash
# Terminal commands for smartcard SSH: yk-add, sc-add, sc-ssh-jump, sc-ssh-win-rdp.
# Sourced by ~/.zshrc through the symlink ~/.config/homebrew-ssh/commands.sh (made by setup-homebrew-ssh.sh).
# Must work in BOTH zsh and bash (tests run each case in both): quote everything, no zsh-only
# syntax (print, <a-b> globs, ${(...)}), no bash-only syntax (arrays are avoided entirely).
# 'function name {' form: zsh doesn't alias-expand it, so an old alias of the same name can't break it.

: "${PKCS11_LIB:=/opt/homebrew/lib/libykcs11.dylib}"
: "${OPENSC_LIB:=/opt/homebrew/lib/opensc-pkcs11.so}"

# Remove-then-add: re-adding an already-loaded card makes the agent say "agent refused operation".
function yk-add {
  ssh-add -e "$PKCS11_LIB" >/dev/null 2>&1
  ssh-add -s "$PKCS11_LIB"
}

# Non-YubiKey cards (e.g. GIDS) via Homebrew OpenSC. Not /Library/OpenSC/...: the agent's -P allowlist refuses it.
function sc-add {
  ssh-add -e "$OPENSC_LIB" >/dev/null 2>&1
  ssh-add -s "$OPENSC_LIB"
}

function _sc_is_port {
  [[ $1 =~ ^[1-9][0-9]{0,4}$ ]] && (($1 <= 65535))
}

# sc-ssh-jump <jump-host> <local-port> <target-host>:<target-port>
# Background port forward localhost:<local-port> -> <target> through <jump-host> (user@host or a
# ~/.ssh/config Host). Logs in with the OpenSC card via the agent, then unloads the card from the
# agent so other apps (e.g. RDP smartcard redirection) can use it. Reuses an existing listener.
function sc-ssh-jump {
  if [[ $# -ne 3 || $3 != ?*:* ]] || ! _sc_is_port "$2" || ! _sc_is_port "${3##*:}"; then
    printf 'usage: sc-ssh-jump <jump-host> <local-port> <target-host>:<target-port>\n' >&2
    return 2
  fi
  local jump=$1 lport=$2 target=$3
  if lsof -nP -iTCP:"$lport" -sTCP:LISTEN >/dev/null 2>&1; then
    printf 'sc-ssh-jump: localhost:%s is already listening, reusing it\n' "$lport"
    return 0
  fi
  if [[ ! -S "$HOME/.ssh/yubikey-agent.sock" ]]; then
    printf 'sc-ssh-jump: Homebrew ssh-agent is not running (run setup-homebrew-ssh.sh)\n' >&2
    return 1
  fi
  sc-add || return 1
  if ! ssh -f -n -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -L "$lport:$target" "$jump"; then
    ssh-add -e "$OPENSC_LIB" >/dev/null 2>&1
    printf 'sc-ssh-jump: could not open the tunnel\n' >&2
    return 1
  fi
  ssh-add -e "$OPENSC_LIB" >/dev/null 2>&1
  printf 'sc-ssh-jump: localhost:%s -> %s via %s (card released from the agent)\n' "$lport" "$target" "$jump"
}

# sc-ssh-win-rdp <jump-host> <local-port> <rdp-host>[:<rdp-port>] [extra sdl-freerdp options...]
# Runs sc-ssh-jump (RDP port defaults to 3389), then opens FreeRDP with smartcard redirection.
# Windows App doesn't redirect these cards; FreeRDP does. /u: /p: (empty) skip FreeRDP's TLS
# credentials dialog without attempting a login, so Windows shows its own (smartcard) login screen.
function sc-ssh-win-rdp {
  if [[ $# -lt 3 ]]; then
    printf 'usage: sc-ssh-win-rdp <jump-host> <local-port> <rdp-host>[:<rdp-port>] [sdl-freerdp options...]\n' >&2
    return 2
  fi
  local jump=$1 lport=$2 target=$3
  shift 3
  [[ $target == *:* ]] || target="$target:3389"
  if ! command -v sdl-freerdp >/dev/null 2>&1; then
    printf 'sc-ssh-win-rdp: sdl-freerdp not found (brew install freerdp)\n' >&2
    return 1
  fi
  sc-ssh-jump "$jump" "$lport" "$target" || return
  sdl-freerdp /v:"localhost:$lport" /u: /p: /sec:tls /cert:tofu /smartcard +dynamic-resolution "$@"
}
