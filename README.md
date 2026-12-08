<div align=center>
  <img width="128" height="128" alt="Dew logo" src="DewShell/assets/dew-logo.png" /><br>
  A macOS Tahoe–style <b>menu bar + Dock</b> for <b>Niri</b>, built on <a href="https://quickshell.org">Quickshell</a>,<br>
  with a real-time <b>Liquid Glass</b> refraction shader, desktop widgets, and a lock screen (<b>DewLock</b>).<br>
  <a href="https://github.com/YaLTeR/niri"><img src="https://img.shields.io/badge/Niri-Compositor-blue?style=for-the-badge&logo=linux&logoColor=white" alt="Niri" /></a>
  <a href="https://wayland.freedesktop.org/"><img src="https://img.shields.io/badge/Wayland-Native-yellow?style=for-the-badge&logo=wayland&logoColor=white" alt="Wayland" /></a>
  <a href="https://quickshell.org/"><img src="https://img.shields.io/badge/Quickshell-Powered-6f42c1?style=for-the-badge" alt="Quickshell" /></a>
  <a href="https://www.qt.io/"><img src="https://img.shields.io/badge/Qt6-QML-41CD52?style=for-the-badge&logo=qt&logoColor=white" alt="Qt6 QML" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-lightgrey?style=for-the-badge" alt="MIT License" /></a>
</div>
<p align="center">
  <a href="#install">Install</a> ·
  <a href="#uninstall">Uninstall</a> ·
  <a href="#niri-configuration">Niri config</a> ·
  <a href="#requirements">Requirements</a>
</p>

---

<img width="1366" height="768" alt="dew" src="https://github.com/user-attachments/assets/ebcfbe30-67ff-4962-b401-cac5cacd6701" />
<!--
### Desktop & Menu Bar
<p align="center">
  <img width="854" alt="DewShell quick showcase" src="https://github.com/user-attachments/assets/b75da31c-73a3-4830-af70-2e0b74f85bf0" />
</p>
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

### DewLock

<table align="center">
  <tr>
    <td align="center" width="50%">
      <img width="100%" alt="DewLock lock screen" src="https://github.com/user-attachments/assets/6ef28e50-612f-4e7b-9822-c0aa0168a6ae" />
      <br>
      <sub>Lock screen</sub>
    </td>
    <td align="center" width="50%">
      <img width="100%" alt="DewLock lock screen with the media player" src="https://github.com/user-attachments/assets/0d15dc6f-8def-47dc-8e42-fa2959e7e5eb" />
      <br>
      <sub>Lock screen media player</sub>
    </td>
  </tr>
</table>
-->

## Install

### One-liner (Niri / lniri)

>[!IMPORTANT]
> Use [Lniri](https://github.com/TattvaOrg/lniri) for the absolute experience because this repo is a part of an eco system created by tattva's contributors.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/TattvaOrg/dew/main/install.sh)"
```

The terminal installer asks whether you want **1) Latest release** or **2) Main rolling**, checks and installs all required dependencies, configures Niri / lniri (`~/.config/niri/dew.kdl` or `~/.config/lniri/dew.kdl`), verifies the installation (rolling back all changes if anything fails), and offers to reboot so DewShell boots cleanly.

Or clone and run locally:

```bash
git clone https://github.com/TattvaOrg/dew.git && cd dew && bash install.sh
```

### Try without installing

```bash
git clone https://github.com/TattvaOrg/dew.git /tmp/dew && qs -p /tmp/dew/DewShell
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

Use `--keep-config` to preserve your saved settings (`~/.config/dew`, `~/.config/dewbar`, `~/.config/dewdock`, `~/.config/dewwidgets`) or `--yes` to skip confirmation.

---

## Niri Configuration

The installer copies `niri-dew/dew.kdl` to `~/.config/niri/dew.kdl`. Add this line to your `~/.config/niri/config.kdl`:

```kdl
include "dew.kdl"
```

Default binds included in `dew.kdl`:

| Keybind | Action |
|---|---|
| `Mod + Space` | Toggle Spotlight |
| `Mod + Z` | Toggle System Settings |
| `Mod + V` | Clipboard History |
| `Mod + Period` | Emoji Picker |
| `Mod + L` | Lock Screen (`DewLock`) |
| `Alt + Tab` / `Alt + Shift + Tab` | Window Switcher |

---

## Requirements

* **Niri** (Wayland compositor with `niri msg` JSON IPC)
* **Quickshell** (`qs` with Wayland, Screencopy, PipeWire, UPower, Mpris, SystemTray, Notifications, and Pam modules)
* **Qt 6.5+** (`qt6-declarative`, `qt6-wayland`, `qt6-shadertools`, `qt6-svg`)
* **Wallpaper daemon:** `awww` (recommended) or `swww`
* **Optional tools:** `grim`, `slurp`, `wf-recorder`, `wl-clipboard`, `cliphist`, `brightnessctl`, `networkmanager`, `bluez`, `libnotify`, `jq`, `zenity`

## Credit

- Rather than creating the universe from scratch ,shell's base is taken from a [MacShell](https://github.com/0-ss/MacShell) and decided to modify it heavily based on own perspective.
