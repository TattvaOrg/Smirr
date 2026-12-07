# DewLock Hyprland IPC integration

DewLock has a dedicated Quickshell IPC endpoint, `lockscreen.lock`. The helper `lock-via-ipc.sh` makes the keybind self-starting: it starts an IPC-capable DewLock instance if needed, waits for it to become ready, then requests the lock. Each lock process exits after unlock; the helper starts a fresh one for the next lock because a Wayland session-lock object should not be reused.

## Install

Copy this `DewLock` directory to `~/.config/quickshell/DewLock/` so `shell.qml` is at `~/.config/quickshell/DewLock/shell.qml`.

To lock before suspend (including the usual laptop lid-close action), run:

```sh
sh ~/.config/quickshell/DewLock/enable-sleep-lock.sh
```

The DewShell Hyprland module runs this setup automatically at compositor startup. It adds DewLock to Hypridle's
`before_sleep_cmd`, keeps any existing Hypridle settings and pre-sleep command, creates a one-time backup of the
original config, and restarts Hypridle to apply the change. This covers lid close when the system's logind policy
actually suspends on lid close; if lid close is configured to do nothing, change that system power policy too.

In your Lua-driven Hyprland config, add:

```lua
hl.bind("SUPER + L", hl.dsp.exec_cmd("sh ~/.config/quickshell/DewLock/lock-via-ipc.sh"))
```

This uses the `hl.bind` / `hl.dsp.exec_cmd` style. Change `SUPER + L` if that key is already used, and adjust the helper path if you installed DewLock elsewhere.

Spotify tracks that expose a Spotify track URI or `open.spotify.com/track/...` URL can use the track's looping Canvas
video as the animated background in expanded artwork mode. Other tracks continue to use their album artwork. Lyrics
prefer synchronized NetEase/LRCLIB results and use Genius as a plain-text fallback; Genius lyrics are not time-synced.

## Direct IPC

If an IPC-capable DewLock instance is currently running, the direct IPC command is:

```sh
qs -c DewLock ipc call lockscreen lock
```

The helper launches the IPC-capable process with `DEWLOCK_DAEMON=1`. Existing setups that run `qs -c DewLock` directly (for example from `dewlock.sh`/hypridle) keep the original one-shot behavior: the session locks immediately and DewLock exits after unlock.

Preview mode is unchanged: `DEWLOCK_PREVIEW=1 qs -c DewLock` opens the visual preview and does not request a real lock.
