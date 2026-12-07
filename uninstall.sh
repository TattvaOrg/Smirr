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
  --keep-config     Keep saved settings (~/.config/macshell, macbar, macdock, macwidgets)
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
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
BIN_DIR="$HOME/.local/bin"
QS_DIR="$CFG_HOME/quickshell"
NIRI_DIR="$CFG_HOME/niri"

if [ "$YES" != 1 ] && [ -t 0 ]; then
    printf "Uninstall MacShell / Smirr and MacLock from %s? [y/N] " "$HOME"
    read -r ans
    case "${ans:-n}" in
        [yY]|[yY][eE][sS]) ;;
        *) echo "Cancelled."; exit 0 ;;
    esac
fi

echo "==> Stopping running MacShell / MacLock processes..."
pkill -u "$(id -u)" -f "(^|/)(qs|quickshell)( .*)? (-c|--config) (MacShell|MacLock)( |\$)" 2>/dev/null || true

if command -v systemctl >/dev/null 2>&1; then
    systemctl --user disable --now macshell-update.timer 2>/dev/null || true
    rm -f "$CFG_HOME/systemd/user/macshell-update.timer" "$CFG_HOME/systemd/user/macshell-update.service"
    systemctl --user daemon-reload 2>/dev/null || true
fi

echo "==> Removing installed shell files..."
rm -rf "$QS_DIR/MacShell" "$QS_DIR/MacLock"
rm -f "$BIN_DIR/macshell-start" "$BIN_DIR/macshell-update" "$BIN_DIR/macshell-install"
rm -f "$NIRI_DIR/macshell.kdl"
rm -rf "$CFG_HOME/hypr-macshell"

if [ -f "$NIRI_DIR/config.kdl" ] && grep -qF 'macshell.kdl' "$NIRI_DIR/config.kdl"; then
    sed -i '/macshell\.kdl/d' "$NIRI_DIR/config.kdl"
    echo "    Removed macshell.kdl include from $NIRI_DIR/config.kdl"
fi

if [ "$KEEP_CONFIG" != 1 ]; then
    echo "==> Removing saved settings and cache..."
    rm -rf "$CFG_HOME/macshell" "$CFG_HOME/macbar" "$CFG_HOME/macdock" "$CFG_HOME/macwidgets" "$CACHE_HOME/macshell"
else
    echo "==> Keeping saved settings (--keep-config)"
fi

echo "Done. Smirr / MacShell has been uninstalled."
