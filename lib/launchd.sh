# shellcheck shell=bash
# launchd.sh: launchctl helpers. Needs common.sh. Uses the modern bootstrap/bootout/enable/disable
# verbs on gui/<uid>, never the legacy load/unload.

is_loaded() { launchctl print "$DOMAIN/$1" >/dev/null 2>&1; }

# print-disabled says '=> disabled' on current macOS and '=> true' on older versions: match both.
# Captured first (no pipe into grep -q) so pipefail can't turn an early grep exit into a false result.
is_disabled() {
  local list re="\"$1\" => (disabled|true)"
  list=$(launchctl print-disabled "$DOMAIN" 2>/dev/null) || true
  [[ $list =~ $re ]]
}

# Print the value of a top-level "<key> = <value>" line from 'launchctl print', if loaded.
service_field() {
  local out
  out=$(launchctl print "$DOMAIN/$1" 2>/dev/null) || return 0
  printf '%s\n' "$out" | awk -F' = ' -v k="$2" '$1 == "\t" k { print $2; exit }'
}

wait_unloaded() {
  local _
  for _ in {1..20}; do
    is_loaded "$1" || return 0
    sleep 0.25
  done
  return 1
}

wait_for_socket() {
  local _
  for _ in {1..20}; do
    [[ -S $SOCK ]] && return 0
    sleep 0.25
  done
  return 1
}

disable_apple_agent() {
  launchctl disable "$DOMAIN/$APPLE_LABEL"
  info "disabled (persists across reboots)"
  if ! is_loaded "$APPLE_LABEL"; then
    info "already not loaded"
    return 0
  fi
  launchctl bootout "$DOMAIN/$APPLE_LABEL" 2>/dev/null || true
  if wait_unloaded "$APPLE_LABEL"; then
    info "unloaded"
  else
    warn "still loaded; it will be gone after a reboot"
  fi
}

enable_apple_agent() {
  launchctl enable "$DOMAIN/$APPLE_LABEL"
  info "enabled"
  if is_loaded "$APPLE_LABEL"; then
    info "already loaded"
  elif launchctl bootstrap "$DOMAIN" "$APPLE_PLIST" 2>/dev/null; then
    info "loaded (socket-activated: it starts on first use)"
  else
    warn "could not load it right now; it will load at next login (reboot recommended)"
  fi
}

# Stop our agent if it runs, clear the stale socket, then enable and load it again.
restart_yk_agent() {
  if is_loaded "$YK_LABEL"; then
    launchctl bootout "$DOMAIN/$YK_LABEL" 2>/dev/null || true
    wait_unloaded "$YK_LABEL" || die "could not unload $YK_LABEL"
    info "stopped old instance"
  fi
  rm -f "$SOCK"
  launchctl enable "$DOMAIN/$YK_LABEL"
  launchctl bootstrap "$DOMAIN" "$PLIST"
  info "loaded and enabled"
  wait_for_socket || die "socket did not appear; check $LOG"
  info "socket is up: $SOCK"
}

stop_yk_agent() {
  if is_loaded "$YK_LABEL"; then
    launchctl bootout "$DOMAIN/$YK_LABEL" 2>/dev/null || true
    wait_unloaded "$YK_LABEL" || true
    info "stopped (any keys/cards it held are dropped)"
  else
    info "was not loaded"
  fi
  launchctl disable "$DOMAIN/$YK_LABEL"
  info "disabled: it will not start at next login"
}
