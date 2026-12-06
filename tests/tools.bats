#!/usr/bin/env bats
# tools/check-sizes.sh enforces the size rules.

setup() {
  load helpers
  sandbox_setup
}

teardown() { sandbox_teardown; }

# make_func NAME BODY_LINES [allow]: print a function with BODY_LINES body lines.
make_func() {
  if [[ ${3:-} == allow ]]; then echo "# size: allow generated in a test"; fi
  echo "$1() {"
  local i
  for ((i = 0; i < $2; i++)); do echo "  echo $i"; done
  echo "}"
}

@test "a 50-line function passes, a 51-line one fails" {
  make_func ok 50 >"$SANDBOX/a.sh"
  run "$REPO/tools/check-sizes.sh" "$SANDBOX/a.sh"
  assert_status 0
  make_func too_long 51 >"$SANDBOX/b.sh"
  run "$REPO/tools/check-sizes.sh" "$SANDBOX/b.sh"
  assert_status 1
  assert_output_has "function too_long is 51 lines"
}

@test "'# size: allow <reason>' lets a long function through" {
  make_func long_but_ok 80 allow >"$SANDBOX/c.sh"
  run "$REPO/tools/check-sizes.sh" "$SANDBOX/c.sh"
  assert_status 0
}

@test "the 'function name {' form is checked too" {
  {
    echo "function sc-thing {"
    for ((i = 0; i < 60; i++)); do echo "  :"; done
    echo "}"
  } >"$SANDBOX/d.sh"
  run "$REPO/tools/check-sizes.sh" "$SANDBOX/d.sh"
  assert_status 1
  assert_output_has "function sc-thing is 60 lines"
}

@test "files over 500 lines fail" {
  for ((i = 0; i < 501; i++)); do echo ":"; done >"$SANDBOX/e.sh"
  run "$REPO/tools/check-sizes.sh" "$SANDBOX/e.sh"
  assert_status 1
  assert_output_has "501 lines (max 500)"
}
