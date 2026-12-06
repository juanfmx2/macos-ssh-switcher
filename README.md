# macos-ssh-switcher: Homebrew OpenSSH + smartcards (PIV / PKCS#11) on macOS

These scripts switch this Mac between two SSH setups:

| Mode | ssh binary | agent | smartcard (`ssh-add -s`) |
|---|---|---|---|
| **Homebrew** (target) | `/opt/homebrew/opt/openssh/bin/ssh` (OpenSSH 10.x + OpenSSL) | `com.user.yubikey-ssh-agent` → `/opt/homebrew/bin/ssh-agent` on `~/.ssh/yubikey-agent.sock` | works |
| **Apple** (stock) | `/usr/bin/ssh` (OpenSSH + LibreSSL) | `com.openssh.ssh-agent` → `/usr/bin/ssh-agent` (socket-activated) | not reliable |

## Files

| File | What it does | Changes the system? |
|---|---|---|
| `setup-homebrew-ssh.sh` | Sets up / repairs Homebrew mode. Safe to run any number of times. | yes |
| `use-apple-ssh.sh` | Switches back to Apple's stock SSH. | yes (launchd only) |
| `status.sh` | Shows which mode is active and whether the agent works. | **no** (read-only) |
| `lib/` | Shared code (`common.sh`, `launchd.sh`, `dotfiles.sh`, `report.sh`), the terminal commands (`shell/commands.sh`) and the file templates (`templates/`). | n/a |
| `tests/`, `tools/`, `Makefile` | Automated checks; see [Development](#development). | no |

Run them as `~/macos-ssh-switcher/<script>` (they're bash scripts for macOS's own `/bin/bash`). None of them need `sudo`.

---

## Why it was broken

1. **Wrong binary in the LaunchAgent.** The old plist ran Apple's `/usr/bin/ssh-agent`. That's an Apple-signed binary with library validation, so it often won't load a Homebrew dylib like `libykcs11.dylib`. You get `agent refused operation`.
2. **A stale socket after every reboot.** `ssh-agent -a ~/.ssh/yubikey-agent.sock` can't bind if the socket file already exists. A shutdown leaves the file behind, so after each boot the agent exited with code 1 and launchd kept retrying it (`runs = 41`, `last exit code = 1`). Then `ssh-add` got `Connection refused` / `agent refused operation`.
3. **A hardcoded library version** (`-P .../yubico-piv-tool/2.7.3/...`). This would break on the next `brew upgrade`.
4. **Re-adding a card that's already loaded** also gives `agent refused operation`. The `yk-add` alias removes the card first, then adds it.

### Why not delete Apple's ssh?
`/usr/bin/ssh*` lives on the **Signed System Volume**, which is read-only and protected by SIP. Removing it means turning off SIP and breaking the system seal, and every macOS update puts it back anyway. Instead we **disable Apple's agent in launchd**, and make sure everything uses Homebrew's binaries and our agent socket. Apple's `/usr/bin/ssh` stays on disk but nothing uses it.

---

## How the mode switch works

The **only thing that decides the mode** is whether `~/.ssh/yubikey-agent.sock` exists, that is, whether the Homebrew agent is running. Both dotfiles check for it:

**`~/.zshrc`** (block between `# >>> homebrew-ssh >>>` and `# <<< homebrew-ssh <<<`)
```zsh
export PKCS11_LIB="/opt/homebrew/lib/libykcs11.dylib"
export OPENSC_LIB="/opt/homebrew/lib/opensc-pkcs11.so"
if [[ -S "$HOME/.ssh/yubikey-agent.sock" ]]; then
  export PATH="/opt/homebrew/opt/openssh/bin:$PATH"     # Homebrew ssh first
  export SSH_AUTH_SOCK="$HOME/.ssh/yubikey-agent.sock"  # our agent
fi
if [[ -r "$HOME/.config/homebrew-ssh/commands.sh" ]]; then
  source "$HOME/.config/homebrew-ssh/commands.sh"       # yk-add, sc-add, sc-ssh-jump, sc-ssh-win-rdp
fi
```

**Terminal commands.** `~/.config/homebrew-ssh/commands.sh` is a **symlink** to `lib/shell/commands.sh` in this repo
(setup creates it), so edits to the commands take effect in new terminals without rerunning setup. If you move the
repo, nothing breaks: the commands just disappear until you rerun setup, and `status.sh` reports the broken link.
The mode logic above stays inline in `.zshrc` on purpose, so switching modes never depends on the repo.
(A hard link wouldn't work: git replaces changed files with new ones, so a hard link would keep the old version.)

**Other smartcards (`sc-add`).** `libykcs11` only talks to YubiKeys: with any other card in the reader,
`pkcs11-tool --module $PKCS11_LIB -L` shows the slot as `(empty)` and `yk-add` fails. `sc-add` loads the card
through Homebrew's OpenSC module instead (e.g. a GIDS card). Notes:
- Use `/opt/homebrew/lib/opensc-pkcs11.so`, **not** `/Library/OpenSC/lib/opensc-pkcs11.so` from the OpenSC `.pkg`
  installer. The agent's `-P` allowlist only matches `/opt/homebrew/Cellar/opensc/*`, so it refuses the `.pkg` copy.
- OpenSC also reads YubiKeys, so with both plugged in, `ssh-add -l` may list the YubiKey key twice. That's harmless.
- Check what the card offers without a PIN: `ssh-keygen -D "$OPENSC_LIB"`.

**Smartcard SSH tunnel and RDP (`sc-ssh-jump`, `sc-ssh-win-rdp`).** Two shell functions for reaching a
smartcard-only Windows machine through an SSH jump host. Host names and ports are always arguments, never
stored in this repo. `<jump-host>` can be `user@host` or a `Host` entry in your own `~/.ssh/config`.
```zsh
sc-ssh-jump    <jump-host> <local-port> <target-host>:<target-port>
sc-ssh-win-rdp <jump-host> <local-port> <rdp-host>[:<rdp-port>] [extra sdl-freerdp options...]

# examples
sc-ssh-jump    jump@gw.example.com 13389 desktop.corp.example:3389
sc-ssh-win-rdp jump@gw.example.com 13389 desktop.corp.example        # RDP port defaults to 3389
sc-ssh-win-rdp my-gw 13389 desktop.corp.example /f                     # extra args go to sdl-freerdp
```
- `sc-ssh-jump` loads the card into the agent (card PIN), opens a background `ssh -f -N -L` through the jump host,
  then **unloads the card from the agent** so the RDP session can use it. If `localhost:<local-port>` is already
  listening, it reuses that tunnel and doesn't ask for the PIN. To close the tunnel: `pkill -f 'ssh -f -n -N .*-L <local-port>:'`.
- `sc-ssh-win-rdp` runs `sc-ssh-jump`, then
  `sdl-freerdp /v:localhost:<port> /u: /p: /sec:tls /cert:tofu /smartcard +dynamic-resolution`. Needs `brew install freerdp`.
  `sdl-freerdp` opens a native macOS window, so XQuartz isn't needed (that's only for `xfreerdp`).
- Why FreeRDP and not Windows App: Windows App on macOS reaches the Windows login screen but doesn't redirect these
  cards. FreeRDP does.
- Why `/u: /p:` (empty): in TLS mode FreeRDP shows a credentials dialog unless both are set, and on macOS that SDL
  dialog closes on its own (`ERRCONNECT_CONNECT_CANCELLED` in `transport_connect_tls`). Empty values skip it without
  attempting a login, so Windows shows its own login screen; pick the smart card under **Sign-in options**.
  `/sec:tls` because NLA would need a password. `/cert:tofu` trusts the server certificate on first use and warns if it changes.
- Window: resizable (`+dynamic-resolution`); **Ctrl+Alt+Enter** toggles full screen; add `/scale-desktop:150` if text is tiny.

**`~/.ssh/config`** (managed block at the top). This also covers GUI apps like VS Code and git clients, which never read `.zshrc`:
```
Match exec "test -S ~/.ssh/yubikey-agent.sock"
    IdentityAgent ~/.ssh/yubikey-agent.sock
Match all
```
`Match all` closes the conditional section, so anything you add below it applies to all hosts as usual.

So the two switch scripts only change **launchd and the socket**. They never need to edit your dotfiles again. Only `setup-homebrew-ssh.sh` writes those blocks, and it does so idempotently.

---

## `setup-homebrew-ssh.sh`, step by step

1. **Prerequisites.** Checks that `/opt/homebrew/bin/ssh-agent` and `/opt/homebrew/lib/libykcs11.dylib` exist. If not, it tells you to `brew install openssh yubico-piv-tool` (and optionally `opensc`).
2. **LaunchAgent.** Writes `~/Library/LaunchAgents/com.user.yubikey-ssh-agent.plist` and validates it with `plutil -lint`. The agent command is:
   ```sh
   /bin/sh -c "rm -f ~/.ssh/yubikey-agent.sock; exec /opt/homebrew/bin/ssh-agent -D -a ~/.ssh/yubikey-agent.sock -P '/opt/homebrew/Cellar/yubico-piv-tool/*,/opt/homebrew/Cellar/opensc/*'"
   ```
   - `rm -f`: deletes the stale socket from the last boot (fix for cause #2).
   - `exec`: the shell replaces itself with ssh-agent, so launchd tracks the real process.
   - `-D`: runs in the foreground, which launchd needs. `-a`: a fixed socket path.
   - `-P`: allowlist of PKCS#11 modules. ssh-agent matches it against the **resolved** path (symlinks followed, so `/opt/homebrew/Cellar/...`). The wildcard means it survives `brew upgrade`.
   - The agent's stderr goes to `~/Library/Logs/yubikey-ssh-agent.log`.
3. **Apple agent off.** Runs `launchctl disable gui/$UID/com.openssh.ssh-agent`, which persists across reboots, plus `bootout`.
4. **Homebrew agent on.** If the agent is loaded, unloads it (`bootout`). Then deletes the socket, runs `launchctl enable` and `launchctl bootstrap`, and waits for the socket to appear.
5. **`~/.zshrc`.** Removes the SSH lines you had added by hand earlier (exact line matches only) and any previous managed block, then appends the current managed block.
6. **`~/.ssh/config`.** Replaces the old unconditional `Host * / IdentityAgent` with the managed `Match exec` block. Any other config you have is kept below it.
7. **Terminal commands.** Creates or repoints the symlink `~/.config/homebrew-ssh/commands.sh` → `lib/shell/commands.sh`. It never overwrites a regular file there.
8. Prints `status.sh`.

Every file it changes is backed up first as `<file>.bak-YYYYMMDD-HHMMSS`. Files that are already correct are left alone.

## `use-apple-ssh.sh`, step by step

1. Runs `launchctl bootout` and `disable` on `com.user.yubikey-ssh-agent`: the agent stops and won't start at login. The plist stays on disk.
2. Deletes `~/.ssh/yubikey-agent.sock`. That turns off the `.zshrc` and `~/.ssh/config` blocks, so new shells use `/usr/bin/ssh` and launchd's `SSH_AUTH_SOCK` (Apple's agent).
3. Runs `launchctl enable` and `bootstrap` on `/System/Library/LaunchAgents/com.openssh.ssh-agent.plist`.
4. Prints `status.sh`.

It does **not** edit dotfiles and does **not** uninstall Homebrew packages. To go back, run `setup-homebrew-ssh.sh`.

> Terminals that are already open keep their old `PATH`/`SSH_AUTH_SOCK`. After switching, open a new terminal, or better, **restart**.

---

## Testing plan (restart test)

1. **Now:** run `~/macos-ssh-switcher/setup-homebrew-ssh.sh` once. This moves your dotfiles to the conditional blocks. Then open a new terminal and run:
   ```zsh
   ~/macos-ssh-switcher/status.sh      # Mode: HOMEBREW..., agent reachable
   yk-add                       # PIV PIN prompt -> "Card added: /opt/homebrew/lib/libykcs11.dylib"
   ssh-add -L                   # shows your YubiKey public key
   ```
2. **Restart the Mac.** Open a terminal (don't run any setup) and run:
   ```zsh
   ~/macos-ssh-switcher/status.sh      # expect: running, "last exit: (never exited)", socket exists
   yk-add
   ssh -T git@github.com        # or: ssh <your-host>
   ```
   If this works, the reboot problem is fixed.
3. *(Optional)* Test the round trip: run `~/macos-ssh-switcher/use-apple-ssh.sh`, open a new terminal, and run `status.sh`. It should say `APPLE SSH`, `/usr/bin/ssh`, and `OpenSSH ... LibreSSL`. Then run `~/macos-ssh-switcher/setup-homebrew-ssh.sh` to switch back.

What `status.sh` reports:
- **Mode:** `HOMEBREW`, `APPLE`, or `MIXED`. `MIXED` means a switch didn't finish; rerun the script for the mode you want.
- The launchd state of both agents (loaded, running, disabled), and the last exit code of our agent.
- Your current shell's `ssh`/`SSH_AUTH_SOCK`, **and** what a new terminal would get (it runs `zsh -i`).
- `ssh-add -l` against the YubiKey socket. Exit 1 ("no identities") just means you haven't run `yk-add` yet.
- The last lines of the agent log.

---

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `agent refused operation` on `ssh-add -s` | The card is already loaded: use `yk-add`, which removes it first. Or the PKCS#11 path isn't allowed by `-P`: check `realpath $PKCS11_LIB` is under `/opt/homebrew/Cellar/yubico-piv-tool/` (and `realpath $OPENSC_LIB` under `/opt/homebrew/Cellar/opensc/`). |
| `yk-add` fails with a non-YubiKey card | `libykcs11` can't see it (slot shows `(empty)`). Use `sc-add`, which goes through OpenSC. |
| FreeRDP closes right away with `ERRCONNECT_CONNECT_CANCELLED` | Its credentials or certificate dialog was cancelled. Use `sc-ssh-win-rdp` (passes `/u: /p:` and `/cert:tofu`). If the server certificate changed, move `~/.config/freerdp/server/localhost_<port>.pem` aside and reconnect. |
| Windows login screen shows no smart card | In Windows App: known not to work with these cards, use `sc-ssh-win-rdp`. In FreeRDP: make sure `/smartcard` was passed and the card is in the reader. |
| `Connection refused` / `Error connecting to agent` | The agent isn't running. Check `status.sh` and the log. Rerun `setup-homebrew-ssh.sh`. |
| `last exit code = 1` in status | Read `~/Library/Logs/yubikey-ssh-agent.log`. |
| Signing fails after unplugging and replugging the YubiKey | The agent's PKCS#11 session is stale: run `yk-add` again. |
| Wrong `ssh` in a terminal | That terminal was opened before the switch: run `exec zsh` or open a new one. |

**Running the agent by hand in debug mode** shows exactly why it refuses something:
```zsh
launchctl bootout gui/$(id -u)/com.user.yubikey-ssh-agent
rm -f ~/.ssh/yubikey-agent.sock
/opt/homebrew/bin/ssh-agent -d -a ~/.ssh/yubikey-agent.sock -P '/opt/homebrew/Cellar/*'
# in another terminal: ssh-add -s "$PKCS11_LIB"
# afterwards: Ctrl-C, then: ~/macos-ssh-switcher/setup-homebrew-ssh.sh
```

## Full rollback (undo everything)

```zsh
~/macos-ssh-switcher/use-apple-ssh.sh                                  # launchd back to Apple
rm ~/Library/LaunchAgents/com.user.yubikey-ssh-agent.plist      # remove our agent definition
rm -r ~/.config/homebrew-ssh                                    # remove the terminal commands link
ls ~/.zshrc.bak-* ~/.ssh/config.bak-*                           # pick the backup from BEFORE the first setup run
cp ~/.zshrc.bak-<stamp> ~/.zshrc                                # ...or just delete the homebrew-ssh blocks
cp ~/.ssh/config.bak-<stamp> ~/.ssh/config
```
Optionally, uninstall the packages with `brew uninstall openssh`. Keep `yubico-piv-tool`/`opensc` if you use the YubiKey elsewhere.

---

## Development

Install the dev tools once: `brew install shellcheck shfmt bats-core` (nothing extra is needed to *run* the scripts).

| Command | What it does |
|---|---|
| `make check` | Everything below; CI runs the same on macOS for every push and pull request. |
| `make lint` | shellcheck on all scripts and tests. |
| `make fmt` / `make fmt-check` | Format with shfmt (style in `.editorconfig`) / show what would change. |
| `make sizes` | Files ≤ 500 lines, functions ≤ 50 lines (`# size: allow <reason>` on the line before a function to exempt it). |
| `make test` | bats tests. They never touch the real system: fake `HOME`, fake Homebrew tree, stubbed `launchctl`/`ssh`/`ssh-add`/`lsof`/`sdl-freerdp`. |
| `make hooks` | Opt in to running `make check` before every commit. |

The rules for changing the code are in `CLAUDE.md`.
