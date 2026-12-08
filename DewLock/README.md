# DewLock Niri / lniri IPC integration

DewLock has a dedicated Quickshell IPC endpoint, `lockscreen.lock`. The helper `lock-via-ipc.sh` makes the keybind self-starting: it starts an IPC-capable DewLock instance if needed, waits for it to become ready, then requests the lock. Each lock process exits after unlock; the helper starts a fresh one for the next lock because a Wayland session-lock object should not be reused.

## Install

Copy this `DewLock` directory to `~/.config/quickshell/DewLock/` so `shell.qml` is at `~/.config/quickshell/DewLock/shell.qml`.

In your Niri / lniri `config.kdl` (or `dew.kdl`), bind:

```kdl
binds {
    Mod+L { spawn "sh" "-c" "~/.config/quickshell/DewLock/lock-via-ipc.sh"; }
}
```

Spotify tracks that expose a Spotify track URI or `open.spotify.com/track/...` URL can use the track's looping Canvas
video as the animated background in expanded artwork mode. Other tracks continue to use their album artwork. Lyrics
prefer synchronized NetEase/LRCLIB results and use Genius as a plain-text fallback; Genius lyrics are not time-synced.

## Direct IPC

If an IPC-capable DewLock instance is currently running, the direct IPC command is:

```sh
qs -c DewLock ipc call lockscreen lock
```

The helper launches the IPC-capable process with `DEWLOCK_DAEMON=1`. Running `qs -c DewLock` directly keeps the one-shot behavior: the session locks immediately and DewLock exits after unlock.

Preview mode is unchanged: `DEWLOCK_PREVIEW=1 qs -c DewLock` opens the visual preview and does not request a real lock.
