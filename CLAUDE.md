# fix-ssh

zsh scripts that switch a macOS (Apple Silicon) machine between Apple's stock SSH and
Homebrew OpenSSH with a launchd-managed `ssh-agent` that can load a YubiKey PIV module
over PKCS#11 (`ssh-add -s`). Read `README.md` for the full background and the user-facing steps.

## Files
- `setup-homebrew-ssh.sh`: sets up or repairs Homebrew mode. Writes the LaunchAgent plist, disables Apple's agent, (re)starts ours, and writes the managed blocks in `~/.zshrc` and `~/.ssh/config`.
- `use-apple-ssh.sh`: switches back to Apple mode by changing launchd state and deleting the socket. It never edits dotfiles.
- `status.sh`: read-only diagnostics. Must never change anything.

## Core design: the mode is "does the socket exist"
`~/.ssh/yubikey-agent.sock` existing means Homebrew mode. Both dotfile blocks are conditional on it:
- `.zshrc`: `if [[ -S ~/.ssh/yubikey-agent.sock ]]` around the PATH prepend and `SSH_AUTH_SOCK`.
- `~/.ssh/config`: `Match exec "test -S ~/.ssh/yubikey-agent.sock"` then `IdentityAgent ...`, closed with `Match all`. The block goes at the **top** of the file, because the first value wins in ssh_config.

Keep that invariant. Switching modes should only touch launchd and the socket; only the setup script writes dotfiles.

## Rules for changing the scripts
- **Idempotent**: running the setup script twice must leave things unchanged. `install_if_changed` only writes when the content differs, and backs up to `<file>.bak-YYYYMMDD-HHMMSS` first.
- Dotfile edits only touch text between `# >>> homebrew-ssh >>>` and `# <<< homebrew-ssh <<<`, plus an **exact-match** list of legacy hand-written lines. Never use pattern-based deletion of user lines.
- Write files with `cat new > target`, not `mv`, so permissions and symlinks survive (`~/.ssh/config` must stay 600).
- No `sudo`, and no writes under `/System` (it's the Signed System Volume). Use `$HOME`-based paths, never hardcoded `/Users/<name>`.
- `set -euo pipefail` is on. Don't end a `{ ... }` group or a function with a bare `cond && cmd`; use `if`.

## Domain gotchas (verified)
- **Apple's `/usr/bin/ssh-agent`** is Apple-signed with library validation, so it often won't load Homebrew dylibs: "agent refused operation". The LaunchAgent must use `/opt/homebrew/bin/ssh-agent`.
- **Stale socket**: `ssh-agent -a <path>` exits 1 if the path already exists, and a shutdown leaves it behind. That's why the plist runs `/bin/sh -c 'rm -f <sock>; exec ssh-agent ...'`.
- **`-D` is required** under launchd (foreground). `-d` is debug mode.
- **`-P` allowlist** is matched against the provider's resolved path (`/opt/homebrew/Cellar/<formula>/<version>/...`), not the `/opt/homebrew/lib` symlink. Use Cellar wildcards, never pinned versions.
- **Adding a provider that's already loaded** also says "agent refused operation". `yk-add` runs `ssh-add -e` before `-s`.
- `launchctl print-disabled` prints `=> disabled` on current macOS (older versions print `=> true`). Match both.
- Apple's agent is socket-activated, so `state = not running` is normal while it's loaded.
- Use `launchctl bootstrap` / `bootout` / `enable` / `disable` with `gui/$(id -u)`, not the legacy `load` / `unload`.

## Testing without touching the real system
- Run `zsh -n <script>` for a syntax check.
- To test dotfile logic, copy `~/.zshrc` and `~/.ssh/config` into a temp dir, then run only the dotfile steps of the setup script with `HOME=<tempdir>`. Run it twice: the second run must report "already up to date".
- To check the ssh config, run `ssh -F <file> -G example.com | grep -i identityagent` with **both** `/usr/bin/ssh` and `/opt/homebrew/bin/ssh`, once with the socket present and once with it absent.
- `status.sh` is safe to run against the live system.
- Only the user runs the setup and switch scripts on the live system, or a restart. Don't run them unless asked.
