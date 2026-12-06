# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154 # used by the .bats files; status/output are set by bats
# Shared test helpers. Every test runs in a throwaway sandbox: HOME, the Homebrew prefix and launchd
# are all fake, so nothing here can touch the real system.
#
# bats runs on macOS /bin/bash 3.2, where a failing [[ ]] does NOT fail a test under set -e.
# Use the assert_* helpers (or [ ]) for every check.

REPO=$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)
STUBS="$REPO/tests/stubs"
FIXTURES="$REPO/tests/fixtures"

# The sandbox path must stay short: unix socket paths are limited to 104 bytes on macOS.
sandbox_setup() {
  SANDBOX=$(mktemp -d "${SANDBOX_ROOT:-/tmp}/hs.XXXXXX")
  export HOME="$SANDBOX/home" BREW_PREFIX="$SANDBOX/brew" STUB_STATE="$SANDBOX/state"
  export PATH="$STUBS:/usr/bin:/bin:/usr/sbin:/sbin"
  unset SSH_AUTH_SOCK
  mkdir -p "$HOME/.ssh" "$STUB_STATE"
  : >"$STUB_STATE/calls"
  fake_brew
}

sandbox_teardown() {
  if [[ -n ${SANDBOX:-} && -d $SANDBOX ]]; then rm -rf "$SANDBOX"; fi
}

# A fake Homebrew tree with the same symlink shape as the real one (lib/ -> Cellar/<formula>/<ver>/).
fake_brew() {
  local c="$BREW_PREFIX/Cellar"
  mkdir -p "$c/yubico-piv-tool/9.9/lib" "$c/opensc/9.9/lib" "$BREW_PREFIX/lib" "$BREW_PREFIX/bin"
  : >"$c/yubico-piv-tool/9.9/lib/libykcs11.dylib"
  : >"$c/opensc/9.9/lib/opensc-pkcs11.so"
  ln -s ../Cellar/yubico-piv-tool/9.9/lib/libykcs11.dylib "$BREW_PREFIX/lib/libykcs11.dylib"
  ln -s ../Cellar/opensc/9.9/lib/opensc-pkcs11.so "$BREW_PREFIX/lib/opensc-pkcs11.so"
  ln -s "$STUBS/ssh-agent" "$BREW_PREFIX/bin/ssh-agent"
  ln -s "$STUBS/ssh-add" "$BREW_PREFIX/bin/ssh-add"
}

# Load the libraries into the test shell (after sandbox_setup, so paths use the fake HOME).
load_libs() {
  # shellcheck source=../lib/common.sh
  source "$REPO/lib/common.sh"
  # shellcheck source=../lib/launchd.sh
  source "$REPO/lib/launchd.sh"
  # shellcheck source=../lib/dotfiles.sh
  source "$REPO/lib/dotfiles.sh"
}

# Fake launchd state.
mark_loaded() { echo "$2" >"$STUB_STATE/loaded.$1"; }
mark_disabled() { : >"$STUB_STATE/disabled.$1"; }
agent_socket() { "$STUBS/make-socket" "$HOME/.ssh/yubikey-agent.sock"; }
calls() { cat "$STUB_STATE/calls"; }

# Checksum of every file and symlink under HOME (content, link target and mode), to prove nothing changed.
home_fingerprint() {
  (
    cd "$HOME" || exit 1
    find . \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r f; do
      if [[ -L $f ]]; then echo "$f -> $(readlink "$f")"; else echo "$f $(stat -f %Lp "$f") $(shasum <"$f")"; fi
    done
  )
}

# Run a command from lib/shell/commands.sh in a fresh bash or zsh (zsh -f: no user rc files).
in_shell() {
  local sh=$1
  shift
  case $sh in
    zsh) zsh -f -c 'source "$1"; shift; "$@"' _ "$REPO/lib/shell/commands.sh" "$@" ;;
    bash) bash --norc --noprofile -c 'source "$1"; shift; "$@"' _ "$REPO/lib/shell/commands.sh" "$@" ;;
  esac
}

fail() {
  printf '%s\n' "$*" >&2
  return 1
}
assert_status() { [ "$status" -eq "$1" ] || fail "expected status $1, got $status. Output:" "$output"; }
assert_output_has() {
  case $output in *"$1"*) ;; *) fail "output lacks '$1'. Output:" "$output" ;; esac
}
assert_output_lacks() {
  case $output in *"$1"*) fail "output unexpectedly has '$1'. Output:" "$output" ;; *) ;; esac
}
assert_file_has() { grep -qF -- "$2" "$1" || fail "$1 lacks '$2'"; }
assert_file_lacks() { if grep -qF -- "$2" "$1"; then fail "$1 unexpectedly has '$2'"; fi; }
assert_eq() { [ "$1" = "$2" ] || fail "expected:" "$2" "got:" "$1"; }
