<h1 align="center">Dew</h1>

<p align="center">
  A macOS Tahoe–style <b>menu bar + Dock</b> for <b>Niri</b>, built on <a href="https://quickshell.org">Quickshell</a>,<br>
  with a real-time <b>Liquid Glass</b> refraction shader, desktop widgets, and a lock screen (<b>MacLock</b>).
</p>

<p align="center">
  <img width="128" height="128" alt="Dew logo" src="MacShell/assets/macshell-logo.png" />
</p>

<p align="center">
  <a href="https://github.com/YaLTeR/niri"><img src="https://img.shields.io/badge/Niri-Compositor-blue?style=for-the-badge&logo=linux&logoColor=white" alt="Niri" /></a>
  <a href="https://wayland.freedesktop.org/"><img src="https://img.shields.io/badge/Wayland-Native-yellow?style=for-the-badge&logo=wayland&logoColor=white" alt="Wayland" /></a>
  <a href="https://quickshell.org/"><img src="https://img.shields.io/badge/Quickshell-Powered-6f42c1?style=for-the-badge" alt="Quickshell" /></a>
  <a href="https://www.qt.io/"><img src="https://img.shields.io/badge/Qt6-QML-41CD52?style=for-the-badge&logo=qt&logoColor=white" alt="Qt6 QML" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-lightgrey?style=for-the-badge" alt="MIT License" /></a>
</p>

<h1 align="center">Showcase</h1>

<p align="center">
  <img width="854" alt="MacShell quick showcase" src="https://github.com/user-attachments/assets/b75da31c-73a3-4830-af70-2e0b74f85bf0" />
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#install">Install</a> ·
  <a href="#uninstall">Uninstall</a> ·
  <a href="#niri-configuration">Niri config</a> ·
  <a href="#requirements">Requirements</a>
</p>

---

## Screenshots

### Desktop & Menu Bar

<p align="center">
  <img width="100%" alt="Desktop: widgets, menu bar on top and Dock at the bottom" src="https://github.com/user-attachments/assets/600f75bc-b4d1-442d-bec5-41ee7dfa5023" />
</p>

<p align="center">
  <img width="486" height="674" alt="Menu bar and popovers" src="https://github.com/user-attachments/assets/95f97669-3d3e-4859-965d-affcb1499f6a" />
</p>

### Dock

<p align="center">
  <img width="100%" alt="Dock with Liquid Glass" src="https://github.com/user-attachments/assets/edf45f8f-b71a-4bc5-9880-46dafbebf47c" />
</p>

### Control Center

<p align="center">
  <img width="313" height="510" alt="Control Center" src="https://github.com/user-attachments/assets/cb6c5708-5786-4328-89bd-24737d39e482" />
</p>

### MacLock

<table align="center">
  <tr>
    <td align="center" width="50%">
      <img width="100%" alt="MacLock lock screen" src="https://github.com/user-attachments/assets/6ef28e50-612f-4e7b-9822-c0aa0168a6ae" />
      <br>
      <sub>Lock screen</sub>
    </td>
    <td align="center" width="50%">
      <img width="100%" alt="MacLock lock screen with the media player" src="https://github.com/user-attachments/assets/0d15dc6f-8def-47dc-8e42-fa2959e7e5eb" />
      <br>
      <sub>Lock screen media player</sub>
    </td>
  </tr>
</table>

---

## Install

### One-liner (Niri)

```bash
git clone https://github.com/TattvaOrg/dew.git && cd dew && bash install.sh
```

### Try without installing

```bash
git clone https://github.com/TattvaOrg/dew.git /tmp/dew && qs -p /tmp/dew/MacShell
```

---

## Uninstall

Run the included uninstall script:

```bash
bash uninstall.sh
```

Or as a one-liner:

```bash
curl -fsSL https://raw.githubusercontent.com/TattvaOrg/dew/main/uninstall.sh | bash
```

Use `--keep-config` to preserve your saved settings (`~/.config/macshell`, `~/.config/macbar`, `~/.config/macdock`, `~/.config/macwidgets`) or `--yes` to skip confirmation.

---

## Niri Configuration

The installer copies `niri-macshell/macshell.kdl` to `~/.config/niri/macshell.kdl`. Add this line to your `~/.config/niri/config.kdl`:

```kdl
include "macshell.kdl"
```

Default binds included in `macshell.kdl`:

| Keybind | Action |
|---|---|
| `Mod + Space` | Toggle Spotlight |
| `Mod + Z` | Toggle System Settings |
| `Mod + V` | Clipboard History |
| `Mod + Period` | Emoji Picker |
| `Mod + L` | Lock Screen (`MacLock`) |
| `Alt + Tab` / `Alt + Shift + Tab` | Window Switcher |

---

## Requirements

* **Niri** (Wayland compositor with `niri msg` JSON IPC)
* **Quickshell** (`qs` with Wayland, Screencopy, PipeWire, UPower, Mpris, SystemTray, Notifications, and Pam modules)
* **Qt 6.5+** (`qt6-declarative`, `qt6-wayland`, `qt6-shadertools`, `qt6-svg`)
* **Wallpaper daemon:** `awww` (recommended) or `swww`
* **Optional tools:** `grim`, `slurp`, `wf-recorder`, `wl-clipboard`, `cliphist`, `brightnessctl`, `networkmanager`, `bluez`, `libnotify`, `jq`, `zenity`
