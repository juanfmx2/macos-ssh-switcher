#!/bin/zsh
# status.sh — READ-ONLY report of which SSH setup is active.
# Changes nothing. Safe to run any time (e.g. right after a reboot).

uid=$(id -u)
domain="gui/$uid"
yk_label="com.user.yubikey-ssh-agent"
apple_label="com.openssh.ssh-agent"
sock="$HOME/.ssh/yubikey-agent.sock"
log="$HOME/Library/Logs/yubikey-ssh-agent.log"

hr() { print -- "\n== $1"; }

# --- launchd state ---------------------------------------------------------
disabled_list=$(launchctl print-disabled "$domain" 2>/dev/null)
is_disabled() { print -r -- "$disabled_list" | grep -Eq "\"$1\" => (disabled|true)"; }

yk_info=$(launchctl print "$domain/$yk_label" 2>/dev/null)
yk_loaded=$([[ -n "$yk_info" ]] && echo yes || echo no)
yk_state=$(print -r -- "$yk_info" | awk -F' = ' '/^\tstate = /{print $2; exit}')
yk_exit=$(print -r -- "$yk_info" | awk -F' = ' '/^\tlast exit code = /{print $2; exit}')

apple_info=$(launchctl print "$domain/$apple_label" 2>/dev/null)
apple_loaded=$([[ -n "$apple_info" ]] && echo yes || echo no)
apple_state=$(print -r -- "$apple_info" | awk -F' = ' '/^\tstate = /{print $2; exit}')

hr "Mode"
if [[ "$yk_state" == running && -S "$sock" ]] && is_disabled "$apple_label"; then
  print "HOMEBREW OpenSSH + YubiKey agent"
elif [[ "$yk_loaded" == no && ! -S "$sock" ]] && ! is_disabled "$apple_label"; then
  print "APPLE SSH (/usr/bin/ssh + Apple ssh-agent)"
else
  print "MIXED / INCONSISTENT — rerun setup-homebrew-ssh.sh or use-apple-ssh.sh"
fi

hr "launchd: $yk_label (Homebrew agent)"
print "  loaded:   $yk_loaded"
print "  state:    ${yk_state:-n/a}"
print "  last exit: ${yk_exit:-n/a}"
print "  disabled: $(is_disabled "$yk_label" && echo yes || echo no)"

hr "launchd: $apple_label (Apple agent)"
print "  loaded:   $apple_loaded"
print "  state:    ${apple_state:-n/a}   (Apple's agent is socket-activated: 'not running' until first use is normal)"
print "  disabled: $(is_disabled "$apple_label" && echo yes || echo no)"

hr "ssh-agent processes"
pgrep -fl ssh-agent || print "  (none running)"

hr "YubiKey agent socket"
if [[ -S "$sock" ]]; then print "  $sock exists"; else print "  $sock MISSING"; fi

hr "This shell"
print "  ssh:           $(command -v ssh)  ->  $(ssh -V 2>&1)"
print "  SSH_AUTH_SOCK: ${SSH_AUTH_SOCK:-<unset>}"

hr "A NEW terminal would get (runs 'zsh -i' to read ~/.zshrc)"
zsh -i -c 'print "  ssh:           $(command -v ssh)  ->  $(ssh -V 2>&1)"; print "  SSH_AUTH_SOCK: ${SSH_AUTH_SOCK:-<unset>}"; print "  PKCS11_LIB:    ${PKCS11_LIB:-<unset>}"; print "  OPENSC_LIB:    ${OPENSC_LIB:-<unset>}"' </dev/null 2>/dev/null

hr "ssh-add -l against the YubiKey agent socket"
if [[ -S "$sock" ]]; then
  SSH_AUTH_SOCK="$sock" /opt/homebrew/bin/ssh-add -l 2>&1 | sed 's/^/  /'
  case ${pipestatus[1]} in
    0) print "  -> agent reachable, has keys" ;;
    1) print "  -> agent reachable, no keys yet (run: yk-add or hp-add)" ;;
    *) print "  -> CANNOT CONNECT to agent" ;;
  esac
else
  print "  (skipped: socket missing)"
fi

hr "~/.ssh/config IdentityAgent lines"
cfg_lines=$(grep -n -i -E 'identityagent|^[[:space:]]*(match|host)[[:space:]]' "$HOME/.ssh/config" 2>/dev/null)
if [[ -n "$cfg_lines" ]]; then print -r -- "$cfg_lines" | sed 's/^/  /'; else print "  (none)"; fi

hr "Agent log ($log), last 10 lines"
if [[ -s "$log" ]]; then tail -n 10 "$log" | sed 's/^/  /'; else print "  (empty — good)"; fi
