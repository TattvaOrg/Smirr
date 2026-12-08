#!/bin/sh
# DewShell Game Mode: frees the GPU/CPU for games, and puts everything back afterwards.
#   dew-gaming.sh on | off | status
# on : saves the current power profile, pauses animated wallpapers (mpvpaper gets SIGSTOP: no decoding at all),
#      and switches to the performance power profile.
# off: restores the saved power profile and resumes mpvpaper. Safe to call twice; "off" without a saved state does nothing.
# DewShell itself drops Liquid Glass to plain blur and stops its live window captures while Game Mode is on.
state="${XDG_RUNTIME_DIR:-/tmp}/dew-gaming.state"

case "$1" in
on)
    if [ ! -f "$state" ]; then
        {
            echo "profile=$(powerprofilesctl get 2>/dev/null)"
        } > "$state"
    fi
    pkill -STOP -x mpvpaper 2>/dev/null
    powerprofilesctl set performance 2>/dev/null
    ;;
off)
    [ -f "$state" ] || exit 0
    . "$state"
    pkill -CONT -x mpvpaper 2>/dev/null
    [ -n "$profile" ] && powerprofilesctl set "$profile" 2>/dev/null
    rm -f "$state"
    ;;
status)
    [ -f "$state" ] && echo on || echo off
    ;;
*)
    echo "usage: $0 on|off|status" >&2; exit 2 ;;
esac
