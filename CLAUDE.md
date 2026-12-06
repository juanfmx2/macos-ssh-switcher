# macos-ssh-switcher

bash scripts that switch a macOS (Apple Silicon) machine between Apple's stock SSH and
Homebrew OpenSSH with a launchd-managed `ssh-agent` that can load PKCS#11 smartcards
(`ssh-add -s`): YubiKey via `libykcs11`, other cards via OpenSC. Read `README.md` for the full
background and the user-facing steps.

## Layout
- Entry points (top level, thin: source `lib/`, run named steps):
  - `setup-homebrew-ssh.sh`: sets up or repairs Homebrew mode. Writes the LaunchAgent plist, disables Apple's agent, (re)starts ours, writes the managed blocks in `~/.zshrc` and `~/.ssh/config`, and symlinks the terminal commands.
  - `use-apple-ssh.sh`: switches back to Apple mode by changing launchd state and deleting the socket. It never edits dotfiles.
  - `status.sh`: read-only diagnostics. Must never change anything (tests prove it).
- `lib/common.sh` (constants, logging, `install_if_changed`, `render_template`), `lib/launchd.sh`, `lib/dotfiles.sh`, `lib/report.sh`.
- `lib/shell/commands.sh`: `yk-add`, `sc-add`, `sc-ssh-jump`, `sc-ssh-win-rdp`. Sourced by `~/.zshrc` through the symlink `~/.config/homebrew-ssh/commands.sh`, so repo edits are live in new terminals.
- `lib/templates/`: the plist, both dotfile blocks and the legacy-lines list. `@NAME@` tokens are filled by `render_template`.
- `tests/` (bats, with `tests/stubs/` for launchctl, ssh, ssh-add, lsof, …), `tools/check-sizes.sh`, `Makefile`.

## Core design: the mode is "does the socket exist"
`~/.ssh/yubikey-agent.sock` existing means Homebrew mode. Both dotfile blocks are conditional on it:
- `.zshrc`: `if [[ -S ~/.ssh/yubikey-agent.sock ]]` around the PATH prepend and `SSH_AUTH_SOCK`.
- `~/.ssh/config`: `Match exec "test -S ~/.ssh/yubikey-agent.sock"` then `IdentityAgent ...`, closed with `Match all`. The block goes at the **top** of the file, because the first value wins in ssh_config.

Keep that invariant. Switching modes should only touch launchd and the socket; only the setup script writes dotfiles.
The mode logic stays **inline** in the `.zshrc` block (never behind the commands symlink), so switching modes never depends on the repo still existing.

## Rules for changing the code
- Run `make check` before committing (lint, format, sizes, tests). `make fmt` fixes formatting. CI runs the same on macOS.
- **bash 3.2** (macOS `/bin/bash`): no `mapfile`, associative arrays, `${x,,}`, or `[[ -v ]]`. With `set -u`, never expand a possibly empty array.
- `lib/shell/commands.sh` must work in **both zsh and bash**: no `print`, zsh globs like `<1-65535>`, or arrays. Define commands as `function name {` (zsh doesn't alias-expand that form). Tests run every case in both shells.
- **Files ≤ 500 lines. Functions ≤ 50 lines**, unless the line before the function says `# size: allow <reason>`. Enforced by `tools/check-sizes.sh`.
- **No heredocs for file content**: put text in `lib/templates/` and render it with `render_template` (it fails on any unreplaced `@TOKEN@`).
- **Idempotent**: running the setup script twice must leave things unchanged. `install_if_changed` only writes when the content differs, and backs up to `<file>.bak-YYYYMMDD-HHMMSS` first.
- Dotfile edits only touch text between `# >>> homebrew-ssh >>>` and `# <<< homebrew-ssh <<<`, plus the **exact-match** list in `lib/templates/legacy-zshrc-lines.txt`. Never use pattern-based deletion of user lines.
- Write files with `cat new > target`, not `mv`, so permissions and symlinks survive (`~/.ssh/config` must stay 600).
- No `sudo`, and no writes under `/System` (it's the Signed System Volume). Use `$HOME`-based paths, never hardcoded `/Users/<name>` (a test greps for it).
- `set -euo pipefail` is on in the entry scripts. Don't end a function or `{ ... }` group with a bare `cond && cmd`; use `if`. Don't pipe a command into `grep -q`/`awk ... exit`: capture its output first, or pipefail can report a false failure.
- Never put company host names or ports in the repo: commands take them as arguments.
- Every system command the scripts call must be looked up on `PATH` (so tests can stub it). Homebrew paths go through `BREW_PREFIX`.

## Domain gotchas (verified)
- **Apple's `/usr/bin/ssh-agent`** is Apple-signed with library validation, so it often won't load Homebrew dylibs: "agent refused operation". The LaunchAgent must use `/opt/homebrew/bin/ssh-agent`.
- **Stale socket**: `ssh-agent -a <path>` exits 1 if the path already exists, and a shutdown leaves it behind. That's why the plist runs `/bin/sh -c 'rm -f <sock>; exec ssh-agent ...'`.
- **`-D` is required** under launchd (foreground). `-d` is debug mode.
- **`-P` allowlist** is matched against the provider's resolved path (`/opt/homebrew/Cellar/<formula>/<version>/...`), not the `/opt/homebrew/lib` symlink. Use Cellar wildcards, never pinned versions. OpenSC from the `.pkg` installer (`/Library/OpenSC/...`) is not allowed; use Homebrew's.
- **Adding a provider that's already loaded** also says "agent refused operation". `yk-add`/`sc-add` run `ssh-add -e` before `-s`.
- `libykcs11` only sees YubiKeys; other cards show as an `(empty)` slot. Use OpenSC (`sc-add`).
- `launchctl print-disabled` prints `=> disabled` on current macOS (older versions print `=> true`). Match both.
- Apple's agent is socket-activated, so `state = not running` is normal while it's loaded.
- Use `launchctl bootstrap` / `bootout` / `enable` / `disable` with `gui/$(id -u)`, not the legacy `load` / `unload`.
- `zsh -i` (used by `status.sh` to preview a new terminal) writes history and Apple Terminal session files unless it runs with `SHELL_SESSIONS_DISABLE=1` and unsets `HISTFILE` before exiting.
- **RDP smartcard login**: Windows App on macOS doesn't redirect these cards; FreeRDP (`sdl-freerdp`) does. In TLS mode FreeRDP opens a credentials dialog unless both `/u:` and `/p:` are given, and on macOS that dialog cancels itself (`ERRCONNECT_CONNECT_CANCELLED` in `transport_connect_tls`). Empty `/u: /p:` skip it without a login attempt.
- Unix socket paths are limited to 104 bytes on macOS (why the test sandbox lives under a short path).

## Testing
- `make check` never touches the live system: each test gets a temp `HOME`, a fake `BREW_PREFIX`, and stubbed `launchctl`/`ssh`/`ssh-add`/`lsof`/`pgrep`/`sdl-freerdp` (calls recorded in `$STUB_STATE/calls`). Set `SANDBOX_ROOT` to move the sandbox (default `/tmp`; keep it short).
- bats runs on bash 3.2, where a failing `[[ ]]` does **not** fail a test: use the `assert_*` helpers in `tests/helpers.bash`.
- When you add a test, break the code on purpose once to see it fail.
- `status.sh` is safe to run against the live system.
- Only the user runs the setup and switch scripts on the live system, or a restart. Don't run them unless asked.
