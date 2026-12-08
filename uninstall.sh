#!/usr/bin/env bash
set -euo pipefail

YES=0
KEEP_CONFIG=0

for arg in "$@"; do
    case "$arg" in
        -y|--yes) YES=1 ;;
        --keep-config) KEEP_CONFIG=1 ;;
        -h|--help)
            cat <<'EOF'
Usage: bash uninstall.sh [OPTIONS]

Options:
  -y, --yes         Skip confirmation prompt
  --keep-config     Keep saved settings (~/.config/dew, dewbar, dewdock, dewwidgets)
  -h, --help        Show this help message
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

CFG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
BIN_DIR="$HOME/.local/bin"
QS_DIR="$CFG_HOME/quickshell"
NIRI_DIR="$CFG_HOME/niri"
LNIRI_DIR="$CFG_HOME/lniri"

if [ "$YES" != 1 ] && [ -t 0 ]; then
    printf "Uninstall Dew (DewShell) and DewLock from %s? [y/N] " "$HOME"
    read -r ans
    case "${ans:-n}" in
        [yY]|[yY][eE][sS]) ;;
        *) echo "Cancelled."; exit 0 ;;
    esac
fi

echo "==> Stopping running DewShell / DewLock processes..."
pkill -u "$(id -u)" -f "(^|/)(qs|quickshell)( .*)? (-c|--config) (DewShell|DewLock)( |\$)" 2>/dev/null || true

if command -v systemctl >/dev/null 2>&1; then
    systemctl --user disable --now dewshell.service 2>/dev/null || true
    systemctl --user disable --now dew-update.timer 2>/dev/null || true
    rm -f "$CFG_HOME/systemd/user/dewshell.service" "$CFG_HOME/systemd/user/dew-update.timer" "$CFG_HOME/systemd/user/dew-update.service"
    systemctl --user daemon-reload 2>/dev/null || true
fi

echo "==> Removing installed shell files..."
rm -rf "$QS_DIR/DewShell" "$QS_DIR/DewLock"
rm -f "$BIN_DIR/dew" "$BIN_DIR/dew-start" "$BIN_DIR/dew-update" "$BIN_DIR/dew-install"
rm -f "$DATA_HOME/applications/dew-settings.desktop" "$DATA_HOME/icons/hicolor/256x256/apps/dew-settings.png"
rm -f "$NIRI_DIR/dew.kdl" "$LNIRI_DIR/dew.kdl"
rm -rf "$CFG_HOME/dew/scripts"

for d in "$NIRI_DIR" "$LNIRI_DIR"; do
    if [ -f "$d/config.kdl" ] && grep -qF 'dew.kdl' "$d/config.kdl"; then
        sed -i '/dew\.kdl/d' "$d/config.kdl"
        echo "    Removed dew.kdl include from $d/config.kdl"
    fi
done

if [ "$KEEP_CONFIG" != 1 ]; then
    echo "==> Removing saved settings and cache..."
    rm -rf "$CFG_HOME/dew" "$CFG_HOME/dewbar" "$CFG_HOME/dewdock" "$CFG_HOME/dewwidgets" "$CACHE_HOME/dew"
else
    echo "==> Keeping saved settings (--keep-config)"
fi

echo "Done. Dew has been uninstalled."
