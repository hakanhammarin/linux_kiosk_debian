# Kiosk OS — Debian 12 + Microsoft Edge

Hardened, minimal kiosk OS based on **Debian 12 Bookworm** (LTS until 2028, extended to 2033).  
Runs Microsoft Edge Stable in full kiosk mode — no address bar, no shortcuts, no escape.  
**Read-only disk with RAM write cache** — equivalent to Windows UWF. Every reboot restores the system to its installed state.

---

## Stack

| Component | Choice | Why |
|---|---|---|
| OS | Debian 12 Bookworm | 5-year LTS, minimal by default, rock solid |
| Display server | Xorg | Widest hardware compatibility |
| Window manager | Openbox | ~4 MB, no compositor overhead |
| Browser | Microsoft Edge Stable | Kiosk mode, Chromium engine, official deb repo |
| Firewall | UFW | Simple, systemd-integrated |
| Write filter | overlayfs + tmpfs | Disk is read-only; writes go to RAM; reboot = pristine |

---

## One-liner install (after base Debian install)

**Wired (ethernet):**
```bash
curl -fsSL https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/kiosk_os/setup.sh \
  | sudo KIOSK_URL="https://10mila.se" bash
```

**WiFi — PSK (password):**
```bash
curl -fsSL https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/kiosk_os/setup.sh \
  | sudo KIOSK_URL="https://10mila.se" WIFI_SSID="MyNetwork" WIFI_PSK="MyPassword" bash
```

**WiFi — open (no password):**
```bash
curl -fsSL https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/kiosk_os/setup.sh \
  | sudo KIOSK_URL="https://10mila.se" WIFI_SSID="MyOpenNetwork" bash
```

**Environment variables:**

| Variable | Default | Description |
|---|---|---|
| `KIOSK_URL` | `https://10mila.se` | URL Edge opens on boot |
| `KIOSK_USER` | `kiosk` | System user that runs the session |
| `WIFI_SSID` | _(empty)_ | WiFi network name — skip WiFi config if not set |
| `WIFI_PSK` | _(empty)_ | WiFi passphrase — omit for open networks |
| `OVERLAYROOT_TMPFS_SIZE` | `512M` | RAM budget for write cache |

> **Security:** The PSK passphrase is hashed with `wpa_passphrase` before being written to disk. The plaintext password is never stored in any file.

---

## Dell Pro 14 PC14250 — Install Guide

### 1. Create bootable USB

**Linux/macOS:**
```bash
# Find your USB device (e.g. /dev/sdb or /dev/disk4)
lsblk   # Linux
diskutil list   # macOS

# Flash (replace /dev/sdX with your device — THIS WIPES THE USB)
sudo dd if=debian-12-amd64-netinst.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

**Windows:** Use [Rufus](https://rufus.ie) — select the ISO, partition: GPT, target: UEFI.

Download ISO: https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/

### 2. BIOS settings on Dell PC14250

Power on → press **F2** immediately to enter BIOS Setup.

| Setting | Value |
|---|---|
| Boot Mode | **UEFI** (keep default) |
| Secure Boot | **Disabled** (for initial install) — re-enable after if desired |
| Boot Order | Move USB to top |
| Fast Boot | **Disabled** (prevents USB boot) |
| TPM | Leave as-is |

Save & Exit → **F10**

### 3. Boot from USB

Power on → press **F12** for the one-time boot menu.  
Select your USB drive (shows as UEFI USB).

### 4. Debian 12 minimal install

At the boot menu choose **Install** (text-based, no GUI needed).

Follow the installer with these choices:

```
Language         → English (or your locale)
Hostname         → kiosk (or any name)
Domain           → (leave blank)
Root password    → set a strong password (for emergencies)
New user         → skip or set (setup.sh creates the kiosk user)
Partitioning     → Guided — use entire disk, all files in one partition
Mirror           → closest to your location
Popularity contest → No
Software selection → [ ] UNCHECK EVERYTHING including "Debian desktop environment"
                    [*] Keep only "standard system utilities" + "SSH server" (optional)
Grub             → Install to /dev/sda (the main disk)
```

> Installing **zero** desktop environment keeps the system at ~800 MB — the setup script adds only what's needed.

### 5. First boot — run setup

Log in as root (or your sudo user) and run the one-liner:

```bash
curl -fsSL https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/kiosk_os/setup.sh \
  | sudo KIOSK_URL="https://yoursite.com" bash
```

Reboot. Edge opens automatically in full kiosk mode with the disk write-protected.

---

## Read-only mode (UWF equivalent)

### How it works

```
┌─────────────────────────────────────────────────────────┐
│                       overlayfs                         │
│                                                         │
│  lower (read-only)        upper (read-write)            │
│  ┌─────────────────┐      ┌─────────────────┐           │
│  │   real disk     │      │   tmpfs (RAM)   │           │
│  │  /dev/sda1 ro   │      │   512 MB        │           │
│  │                 │      │                 │           │
│  │  OS + kiosk     │      │  session writes │           │
│  │  config is      │      │  go here only   │           │
│  │  permanent      │      │                 │           │
│  └─────────────────┘      └────────┬────────┘           │
│                                    │ REBOOT              │
│                                    ▼                     │
│                              RAM wiped                   │
│                              disk unchanged              │
└─────────────────────────────────────────────────────────┘
```

- **All writes** during a session (Edge cache, cookies, logs, temp files) go to RAM
- **Reboot = factory reset** — disk is never modified after initial setup
- **No wear** on the SSD from constant writes
- The kiosk config, bookmarks, and OS are permanently stored in the read-only lower layer

### RAM cache size

Default: **512 MB**. Override when running setup:

```bash
curl -fsSL .../setup.sh | sudo KIOSK_URL="https://10mila.se" OVERLAYROOT_TMPFS_SIZE=1G bash
```

Recommended: at least 256 MB for Edge to run comfortably.

---

## Maintenance — updating the system

Because the disk is read-only, you must temporarily disable the overlay to make persistent changes.

### Toggle script

```bash
sudo bash readonly_toggle.sh disable   # removes overlay from GRUB, rebuilds initramfs
# → reboot into writable mode
sudo apt upgrade                       # make changes normally
sudo bash readonly_toggle.sh enable    # re-enables overlay
# → reboot back into read-only kiosk mode
```

Auto-toggle (detects current state):
```bash
sudo bash readonly_toggle.sh
```

### What can I change while running under overlay?

Changes made while the overlay is active are **session-only** (RAM). They are lost on reboot. This is expected behaviour — it mirrors Windows UWF.

To make a permanent change you must disable the overlay first.

---

## What the script does

1. `apt upgrade` — patches the base system
2. Installs: Xorg, Openbox, unclutter, UFW, Edge dependencies
3. Adds Microsoft's official APT repo + GPG key, installs `microsoft-edge-stable`
4. Creates the kiosk system user (password locked)
5. Configures **systemd getty autologin** on tty1 (no display manager)
6. `.bash_profile` → `startx` on tty1 login
7. `.xinitrc` — launches Edge in kiosk mode with a **watchdog restart loop**
8. `openbox/rc.xml` — all keyboard shortcuts stripped, windows fullscreen/no-decoration
9. `xorg.conf.d/10-kiosk.conf` — `DontVTSwitch`, `DontZap` (disables Ctrl+Alt+Backspace)
10. Edge bookmarks (`Bookmarks` JSON) + managed policy (`/etc/opt/edge/policies/managed/kiosk.json`) with pinned favorites: 10mila.se, online.10mila.se, 10milatv.10mila.se
11. UFW firewall — deny all inbound (SSH allowed, remove if not needed)
12. Disables: bluetooth, avahi, CUPS, ModemManager
13. Purges: cron, at, rpcbind, telnet, postfix
14. **Installs overlayroot initramfs hook** — disk becomes read-only on next boot
15. Patches GRUB with `overlayroot` kernel parameter, rebuilds initramfs

---

## Post-install hardening (optional)

```bash
# Remove SSH access (if not managing remotely)
sudo ufw delete allow 22/tcp
sudo apt purge openssh-server

# Disable power button (prevent accidental shutdown)
echo 'HandlePowerKey=ignore' | sudo tee -a /etc/systemd/logind.conf
sudo systemctl restart systemd-logind
```

---

## Changing the kiosk URL later

```bash
# Edit .xinitrc as root and update the URL, then reboot
sudo nano /home/kiosk/.xinitrc
sudo reboot
```

---

## Touchpad / mouse troubleshooting

The setup script installs `xserver-xorg-input-libinput` and writes `/etc/X11/xorg.conf.d/40-libinput.conf` with:

- Tap-to-click enabled
- Natural scrolling enabled
- Disable-while-typing enabled

If the touchpad still does not work after a reboot:

```bash
# Check what Xorg found at startup
grep -i "input\|synaptic\|libinput\|touchpad" /var/log/Xorg.0.log

# List all detected input devices
xinput list

# Check if the kernel sees the touchpad at all
libinput list-devices | grep -A5 -i touch
```

**Dell PC14250 specific:** The touchpad uses the I2C-HID bus. If `libinput list-devices` shows the device but Xorg ignores it, verify the kernel module is loaded:

```bash
lsmod | grep i2c_hid
# If missing:
sudo modprobe i2c_hid_acpi
# To make it persistent:
echo "i2c_hid_acpi" | sudo tee /etc/modules-load.d/touchpad.conf
```

After adding the module, rebuild initramfs and reboot:
```bash
sudo update-initramfs -u
sudo reboot
```

---

## Edge kiosk flags used

| Flag | Effect |
|---|---|
| `--kiosk` | True kiosk mode: full screen, no address bar, no tab bar |
| `--no-first-run` | Skip welcome/setup wizard |
| `--disable-infobars` | No "controlled by automation" bar |
| `--disable-extensions` | No extension loading |
| `--disable-sync` | No Google/MS account sync |
| `--incognito` | Session cleared on restart |
| `--disable-pinch` | No pinch-to-zoom |
| `--noerrdialogs` | No crash/error dialogs |
| `--check-for-update-interval=604800` | Weekly update check (not on every launch) |
