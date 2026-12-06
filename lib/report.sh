# shellcheck shell=bash
# report.sh: read-only checks for status.sh. Needs common.sh and launchd.sh. Must never change anything.

hr() { printf '\n== %s\n' "$1"; }
yes_no() { if "$@"; then echo yes; else echo no; fi; }

# HOMEBREW, APPLE or MIXED. HOMEBREW = our agent running + socket present + Apple's agent disabled.
detect_mode() {
  local yk_state
  yk_state=$(service_field "$YK_LABEL" state)
  if [[ $yk_state == running && -S $SOCK ]] && is_disabled "$APPLE_LABEL"; then
    echo HOMEBREW
  elif ! is_loaded "$YK_LABEL" && [[ ! -S $SOCK ]] && ! is_disabled "$APPLE_LABEL"; then
    echo APPLE
  else
    echo MIXED
  fi
}

report_mode() {
  hr "Mode"
  case $(detect_mode) in
    HOMEBREW) echo "HOMEBREW OpenSSH + YubiKey agent" ;;
    APPLE) echo "APPLE SSH (/usr/bin/ssh + Apple ssh-agent)" ;;
    *) echo "MIXED / INCONSISTENT — rerun setup-homebrew-ssh.sh or use-apple-ssh.sh" ;;
  esac
}

report_launchd() {
  local state
  hr "launchd: $YK_LABEL (Homebrew agent)"
  echo "  loaded:   $(yes_no is_loaded "$YK_LABEL")"
  state=$(service_field "$YK_LABEL" state)
  echo "  state:    ${state:-n/a}"
  state=$(service_field "$YK_LABEL" "last exit code")
  echo "  last exit: ${state:-n/a}"
  echo "  disabled: $(yes_no is_disabled "$YK_LABEL")"

  hr "launchd: $APPLE_LABEL (Apple agent)"
  echo "  loaded:   $(yes_no is_loaded "$APPLE_LABEL")"
  state=$(service_field "$APPLE_LABEL" state)
  echo "  state:    ${state:-n/a}   (Apple's agent is socket-activated: 'not running' until first use is normal)"
  echo "  disabled: $(yes_no is_disabled "$APPLE_LABEL")"
}

report_processes() {
  hr "ssh-agent processes"
  pgrep -fl ssh-agent || echo "  (none running)"
  hr "YubiKey agent socket"
  if [[ -S $SOCK ]]; then echo "  $SOCK exists"; else echo "  $SOCK MISSING"; fi
}

report_shells() {
  hr "This shell"
  echo "  ssh:           $(command -v ssh)  ->  $(ssh -V 2>&1)"
  echo "  SSH_AUTH_SOCK: ${SSH_AUTH_SOCK:-<unset>}"
  hr "A NEW terminal would get (runs 'zsh -i' to read ~/.zshrc)"
  # Read-only: no Terminal session files, and HISTFILE is unset before exit so no history is written.
  # shellcheck disable=SC2016 # expanded by the new zsh, not here
  SHELL_SESSIONS_DISABLE=1 zsh -i -c '
    print "  ssh:           $(command -v ssh)  ->  $(ssh -V 2>&1)"
    print "  SSH_AUTH_SOCK: ${SSH_AUTH_SOCK:-<unset>}"
    print "  PKCS11_LIB:    ${PKCS11_LIB:-<unset>}"
    print "  OPENSC_LIB:    ${OPENSC_LIB:-<unset>}"
    print "  commands:      $(whence -w sc-ssh-win-rdp 2>/dev/null || print "sc-ssh-win-rdp: none")"
    unset HISTFILE
  ' </dev/null 2>/dev/null
}

report_commands_link() {
  hr "Terminal commands link"
  if [[ -L $COMMANDS_LINK && -r $COMMANDS_LINK ]]; then
    echo "  $COMMANDS_LINK -> $(readlink "$COMMANDS_LINK")"
  elif [[ -L $COMMANDS_LINK ]]; then
    echo "  $COMMANDS_LINK is BROKEN (-> $(readlink "$COMMANDS_LINK")): rerun setup-homebrew-ssh.sh"
  else
    echo "  $COMMANDS_LINK MISSING (yk-add, sc-add, sc-ssh-* unavailable): run setup-homebrew-ssh.sh"
  fi
}

report_agent_keys() {
  hr "ssh-add -l against the YubiKey agent socket"
  if [[ ! -S $SOCK ]]; then
    echo "  (skipped: socket missing)"
    return 0
  fi
  local out rc=0
  out=$(SSH_AUTH_SOCK="$SOCK" "$BREW_SSH_ADD" -l 2>&1) || rc=$?
  printf '%s\n' "$out" | sed 's/^/  /'
  case $rc in
    0) echo "  -> agent reachable, has keys" ;;
    1) echo "  -> agent reachable, no keys yet (run: yk-add or sc-add)" ;;
    *) echo "  -> CANNOT CONNECT to agent" ;;
  esac
}

report_files() {
  local lines
  # shellcheck disable=SC2088 # heading text
  hr "~/.ssh/config IdentityAgent lines"
  lines=$(grep -n -i -E 'identityagent|^[[:space:]]*(match|host)[[:space:]]' "$SSH_CONFIG" 2>/dev/null) || true
  if [[ -n $lines ]]; then printf '%s\n' "$lines" | sed 's/^/  /'; else echo "  (none)"; fi
  hr "Agent log ($LOG), last 10 lines"
  if [[ -s $LOG ]]; then tail -n 10 "$LOG" | sed 's/^/  /'; else echo "  (empty — good)"; fi
}
