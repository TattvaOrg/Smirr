# DewGreeter: Dew SDDM Login Theme

DewGreeter installs **SDDM** (`sddm.service`) as your display manager and applies the macOS Tahoe-style Liquid Glass **Dew SDDM theme** (`/usr/share/sddm/themes/dew-sddm/`).

## Set it up

Install DewShell first, then run:

```sh
dew login-screen
# or:
dew-install --login-screen
```

This will:

- Install `sddm` if not already installed (`pacman`, `dnf`, or `apt`).
- Install the Dew Qt6 SDDM theme to `/usr/share/sddm/themes/dew-sddm/` and sync your wallpaper, avatar, and clock format.
- Write `/etc/sddm.conf.d/dew-theme.conf` with `Current=dew-sddm`.
- Remember your previous display manager (GDM, LightDM, greetd, etc.), disable it, and enable `sddm.service`.

## Preview without rebooting

```sh
sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/dew-sddm
```

## Remove it

```sh
dew remove-login-screen
# or:
dew-install --remove-login-screen
```

Removes `/etc/sddm.conf.d/dew-theme.conf` and `/usr/share/sddm/themes/dew-sddm/`, and restores your previous display manager.
