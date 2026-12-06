#!/usr/bin/env bats
# The LaunchAgent plist template and render_template.

setup() {
  load helpers
  sandbox_setup
  load_libs
}

teardown() { sandbox_teardown; }

render_plist() {
  render_template "$TEMPLATES/yubikey-ssh-agent.plist.in" \
    LABEL="$YK_LABEL" REPO_DIR="$REPO_DIR" SOCK="$SOCK" AGENT="$BREW_AGENT" \
    LOG="$LOG" BREW_PREFIX="$BREW_PREFIX"
}

@test "rendered plist is valid and runs the Homebrew agent the launchd way" {
  render_plist >"$SANDBOX/agent.plist"
  run plutil -lint "$SANDBOX/agent.plist"
  assert_status 0
  local args
  args=$(plutil -extract ProgramArguments.2 raw "$SANDBOX/agent.plist")
  assert_eq "$args" "rm -f $SOCK; exec $BREW_AGENT -D -a $SOCK -P '$BREW_PREFIX/Cellar/yubico-piv-tool/*,$BREW_PREFIX/Cellar/opensc/*'"
  assert_eq "$(plutil -extract Label raw "$SANDBOX/agent.plist")" "$YK_LABEL"
  assert_eq "$(plutil -extract KeepAlive raw "$SANDBOX/agent.plist")" "true"
}

@test "render_template escapes sed-special characters in values" {
  printf 'a=@X@\n' >"$SANDBOX/t.in"
  run render_template "$SANDBOX/t.in" X='p|q&r\s/t'
  assert_status 0
  assert_eq "$output" 'a=p|q&r\s/t'
}

@test "render_template fails on a token with no value" {
  printf '@X@ @Y@\n' >"$SANDBOX/t.in"
  run render_template "$SANDBOX/t.in" X=1
  assert_status 1
  assert_output_has "unreplaced token"
}

@test "no hard-coded home directories in scripts or templates" {
  run grep -rn -E '/Users/|C:\\Users' "$REPO/lib" "$REPO"/*.sh "$REPO/tools"
  assert_status 1
}
