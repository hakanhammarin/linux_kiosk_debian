#!/usr/bin/env bash
# =============================================================================
# Kiosk OS Setup — Debian 12 (Bookworm) + Microsoft Edge
# Target hardware: Dell Pro 14 PC14250
# =============================================================================
# One-liner usage:
#   curl -fsSL https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/kiosk_os/setup.sh \
#     | sudo KIOSK_URL="https://yoursite.com" bash
# =============================================================================

set -euo pipefail

# ─── Config (override via env vars before piping) ────────────────────────────
KIOSK_URL="${KIOSK_URL:-https://10mila.se}"
KIOSK_USER="${KIOSK_USER:-kiosk}"

# ─── Colors ──────────────────────────────────────────────────────────────────
G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; N='\033[0m'
log()  { echo -e "${G}[+]${N} $*"; }
warn() { echo -e "${Y}[!]${N} $*"; }
die()  { echo -e "${R}[-]${N} $*" >&2; exit 1; }

# ─── Preflight ────────────────────────────────────────────────────────────────
[[ $EUID -ne 0 ]]           && die "Run as root (sudo bash setup.sh)"
[[ ! -f /etc/debian_version ]] && die "Debian/Ubuntu required"

log "Kiosk URL : $KIOSK_URL"
log "Kiosk user: $KIOSK_USER"

# ─── 1. Base system ──────────────────────────────────────────────────────────
log "Updating system..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get upgrade -y -q
apt-get autoremove -y -q --purge

# ─── 2. Minimal display stack ────────────────────────────────────────────────
log "Installing minimal X11 + Openbox..."
apt-get install -y --no-install-recommends \
    xorg \
    openbox \
    x11-xserver-utils \
    unclutter \
    curl \
    wget \
    gnupg \
    ufw \
    libgtk-3-0 \
    libnss3 \
    libxss1 \
    libxtst6 \
    xdg-utils \
    libatspi2.0-0 \
    libu2f-udev \
    libvulkan1

# ─── 3. Microsoft Edge Stable ────────────────────────────────────────────────
log "Installing Microsoft Edge (stable)..."
EDGE_KEY=/usr/share/keyrings/microsoft-edge.gpg
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
    | gpg --dearmor -o "$EDGE_KEY"
echo "deb [arch=amd64 signed-by=$EDGE_KEY] \
https://packages.microsoft.com/repos/edge stable main" \
    > /etc/apt/sources.list.d/microsoft-edge.list
apt-get update -q
apt-get install -y microsoft-edge-stable

# ─── 4. Kiosk user ───────────────────────────────────────────────────────────
log "Creating kiosk user '$KIOSK_USER'..."
if ! id "$KIOSK_USER" &>/dev/null; then
    useradd -m -s /bin/bash "$KIOSK_USER"
fi
passwd -l "$KIOSK_USER"   # Lock — no password login possible

# ─── 5. Auto-login on tty1 (no display manager needed) ───────────────────────
log "Configuring tty1 auto-login..."
GETTY_OVERRIDE=/etc/systemd/system/getty@tty1.service.d
mkdir -p "$GETTY_OVERRIDE"
cat > "$GETTY_OVERRIDE/autologin.conf" <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ${KIOSK_USER} --noclear %I \$TERM
EOF

# ─── 6. .bash_profile → startx on tty1 ──────────────────────────────────────
cat > "/home/${KIOSK_USER}/.bash_profile" <<'PROFILE'
if [[ -z "${DISPLAY-}" && "$(tty)" == /dev/tty1 ]]; then
    exec startx -- -nocursor 2>/tmp/xorg.log
fi
PROFILE

# ─── 7. .xinitrc — session with Edge watchdog ────────────────────────────────
cat > "/home/${KIOSK_USER}/.xinitrc" <<XINITRC
#!/usr/bin/env bash

# Disable screen saver and DPMS (manage via Edge policy if desired)
xset s off
xset s noblank
xset -dpms

# Hide cursor after 3 s of inactivity
unclutter -idle 3 -root &

# Start Openbox (window manager)
openbox &
sleep 0.8

# Edge kiosk watchdog — restart on crash
while true; do
    microsoft-edge-stable \\
        --kiosk "${KIOSK_URL}" \\
        --no-first-run \\
        --disable-infobars \\
        --disable-session-crashed-bubble \\
        --no-default-browser-check \\
        --disable-pinch \\
        --overscroll-history-navigation=0 \\
        --disable-features=TranslateUI,Translate,SidePanelPinnedTabsEnabled \\
        --disable-background-networking \\
        --disable-component-update \\
        --disable-sync \\
        --disable-extensions \\
        --disable-notifications \\
        --disable-popup-blocking \\
        --noerrdialogs \\
        --check-for-update-interval=604800 \\
        --incognito \\
        2>/tmp/edge.log
    sleep 2
done
XINITRC
chmod +x "/home/${KIOSK_USER}/.xinitrc"

# ─── 8. Openbox config — strip all keyboard shortcuts ────────────────────────
log "Configuring Openbox for kiosk mode..."
mkdir -p "/home/${KIOSK_USER}/.config/openbox"
cat > "/home/${KIOSK_USER}/.config/openbox/rc.xml" <<'OBRC'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_config xmlns="http://openbox.org/3.4/rc"
                xmlns:xi="http://www.w3.org/2001/XInclude">
  <resistance><strength>10</strength><screen_edge_strength>20</screen_edge_strength></resistance>
  <focus><focusNew>yes</focusNew><followMouse>no</followMouse><focusLast>yes</focusLast><underMouse>no</underMouse><focusDelay>200</focusDelay><raiseOnFocus>no</raiseOnFocus></focus>
  <placement><policy>Smart</policy></placement>
  <theme><name>Clearlooks</name><titleLayout>NLIMC</titleLayout></theme>
  <desktops><number>1</number><firstdesk>1</firstdesk><popup>yes</popup></desktops>

  <!-- Disable ALL keyboard shortcuts -->
  <keyboard>
    <chainQuitKey>C-g</chainQuitKey>
    <!-- No keybinds defined = no shortcuts available -->
  </keyboard>

  <!-- Disable all mouse context menus -->
  <mouse>
    <dragThreshold>8</dragThreshold>
    <doubleClickTime>200</doubleClickTime>
    <screenEdgeWarpTime>400</screenEdgeWarpTime>
    <screenEdgeWarpMouse>false</screenEdgeWarpMouse>
    <context name="Desktop"><mousebind button="Up" action="Press"/></context>
    <context name="Root"><mousebind button="Up" action="Press"/></context>
  </mouse>

  <!-- All windows: no decoration, maximized -->
  <applications>
    <application class="*">
      <decor>no</decor>
      <maximized>yes</maximized>
      <fullscreen>yes</fullscreen>
      <focus>yes</focus>
      <skip_pager>yes</skip_pager>
      <skip_taskbar>yes</skip_taskbar>
    </application>
  </applications>
</openbox_config>
OBRC

# ─── 9. Xorg hardening — no VT switch, no Ctrl+Alt+BS ────────────────────────
log "Hardening Xorg..."
mkdir -p /etc/X11/xorg.conf.d
cat > /etc/X11/xorg.conf.d/10-kiosk.conf <<'XORG'
Section "ServerFlags"
    Option "DontVTSwitch"  "true"
    Option "DontZap"       "true"
    Option "BlankTime"     "0"
    Option "StandbyTime"   "0"
    Option "SuspendTime"   "0"
    Option "OffTime"       "0"
EndSection
XORG

# ─── 10. Edge bookmarks + policy ────────────────────────────────────────────
log "Configuring Edge bookmarks and policy..."
EDGE_PROFILE="/home/${KIOSK_USER}/.config/microsoft-edge/Default"
mkdir -p "$EDGE_PROFILE"

# Bookmarks (visible in bookmark bar when not in --kiosk mode)
cat > "$EDGE_PROFILE/Bookmarks" <<'BOOKMARKS'
{
   "checksum": "",
   "roots": {
      "bookmark_bar": {
         "children": [
            {"id":"1","name":"10-mila","type":"url","url":"https://10mila.se"},
            {"id":"2","name":"Online","type":"url","url":"https://online.10mila.se"},
            {"id":"3","name":"10milaTv","type":"url","url":"https://10milatv.10mila.se"}
         ],
         "id":"4","name":"Bookmarks bar","type":"folder"
      },
      "other":  {"children":[],"id":"5","name":"Other bookmarks","type":"folder"},
      "synced": {"children":[],"id":"6","name":"Mobile bookmarks","type":"folder"}
   },
   "version": 1
}
BOOKMARKS

# Edge managed policy — enforces bookmark bar + locks down settings
EDGE_POLICY_DIR="/etc/opt/edge/policies/managed"
mkdir -p "$EDGE_POLICY_DIR"
cat > "$EDGE_POLICY_DIR/kiosk.json" <<POLICY
{
  "BookmarkBarEnabled": true,
  "BrowserSignin": 0,
  "SyncDisabled": true,
  "PasswordManagerEnabled": false,
  "AutofillAddressEnabled": false,
  "AutofillCreditCardEnabled": false,
  "DefaultPopupsSetting": 2,
  "DefaultNotificationsSetting": 2,
  "TranslateEnabled": false,
  "SpellcheckEnabled": false,
  "SearchSuggestEnabled": false,
  "MetricsReportingEnabled": false,
  "SendSiteInfoToImproveServices": false,
  "AlternateErrorPagesEnabled": false,
  "ManagedFavorites": [
    {"name": "10-mila",   "url": "https://10mila.se"},
    {"name": "Online",    "url": "https://online.10mila.se"},
    {"name": "10milaTv",  "url": "https://10milatv.10mila.se"}
  ]
}
POLICY

# ─── 11. Fix ownership ───────────────────────────────────────────────────────
chown -R "${KIOSK_USER}:${KIOSK_USER}" "/home/${KIOSK_USER}"

# ─── 12. Firewall ────────────────────────────────────────────────────────────
log "Configuring UFW firewall..."
ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment "SSH (remove if not needed)"
ufw --force enable

# ─── 13. Disable unnecessary services ────────────────────────────────────────
log "Disabling unnecessary services..."
SERVICES=(bluetooth avahi-daemon cups ModemManager wpa_supplicant)
for svc in "${SERVICES[@]}"; do
    systemctl disable --now "$svc" 2>/dev/null || true
done

# ─── 14. Remove bloatware ────────────────────────────────────────────────────
log "Removing bloatware..."
BLOAT=(
    at anacron cron
    rpcbind nfs-common
    telnet
    samba*
    postfix
    exim*
)
apt-get purge -y "${BLOAT[@]}" 2>/dev/null || true
apt-get autoremove -y --purge
apt-get clean

# ─── 15. Reload systemd ──────────────────────────────────────────────────────
systemctl daemon-reload

# ─── 16. Read-only overlay (UWF equivalent) ───────────────────────────────────
# Overlayfs: disk = read-only lower, RAM tmpfs = upper.
# All writes during a session go to RAM → reboot = pristine state.
log "Installing overlayfs / read-only mode (UWF equivalent)..."

TMPFS_SIZE="${OVERLAYROOT_TMPFS_SIZE:-512M}"   # override via env if needed

# 16a. initramfs hook ─────────────────────────────────────────────────────────
cat > /etc/initramfs-tools/scripts/init-bottom/overlayroot <<'HOOK'
#!/bin/sh
# overlayroot initramfs hook
# Activated when kernel cmdline contains: overlayroot
PREREQS=""
prereqs() { echo "$PREREQS"; }
case "$1" in
    prereqs) prereqs; exit 0;;
esac

. /scripts/functions

grep -q "overlayroot" /proc/cmdline || exit 0

log_begin_msg "overlayroot: mounting tmpfs overlay over read-only root"

MNT=/run/overlayroot
mkdir -p "${MNT}/lower" "${MNT}/rw"

# Move the already-mounted root to lower
mount --move "${rootmnt}" "${MNT}/lower" \
    || panic "overlayroot: could not move rootmnt to lower"

# Re-mount lower as read-only
mount -o remount,ro "${MNT}/lower" \
    || panic "overlayroot: could not remount lower read-only"

# tmpfs upper layer (all writes go here — lost on reboot)
TMPFS_SIZE="$(grep -o 'overlayroot.tmpfs=[^ ]*' /proc/cmdline | cut -d= -f2)"
TMPFS_SIZE="${TMPFS_SIZE:-512M}"
mount -t tmpfs -o "mode=0755,size=${TMPFS_SIZE}" overlayroot-tmpfs "${MNT}/rw" \
    || panic "overlayroot: could not mount tmpfs"

mkdir -p "${MNT}/rw/upper" "${MNT}/rw/work"

# Overlay: lower=disk(ro) + upper=ram(rw)
mount -t overlay overlay \
    -o "lowerdir=${MNT}/lower,upperdir=${MNT}/rw/upper,workdir=${MNT}/rw/work" \
    "${rootmnt}" \
    || panic "overlayroot: overlay mount failed"

# Expose internals inside new root (needed by maintenance script)
mkdir -p "${rootmnt}/run/overlayroot"
mount --bind "${MNT}" "${rootmnt}/run/overlayroot"

log_end_msg
HOOK
chmod +x /etc/initramfs-tools/scripts/init-bottom/overlayroot

# 16b. Add initramfs module list entry
grep -q "^overlay" /etc/initramfs-tools/modules 2>/dev/null \
    || echo "overlay" >> /etc/initramfs-tools/modules

# 16c. Patch GRUB — add overlayroot + tmpfs size to cmdline
GRUB_CFG=/etc/default/grub
# Remove any previous overlayroot entries so we stay idempotent
sed -i 's/ overlayroot[^ "]*//g' "$GRUB_CFG"
# Inject into GRUB_CMDLINE_LINUX_DEFAULT
sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=\"\(.*\)\"|GRUB_CMDLINE_LINUX_DEFAULT=\"\1 overlayroot overlayroot.tmpfs=${TMPFS_SIZE}\"|" \
    "$GRUB_CFG"

# 16d. Rebuild initramfs + GRUB
log "Rebuilding initramfs (this takes ~30 s)..."
update-initramfs -u -k all -v 2>&1 | tail -5
update-grub

# ─── Done ─────────────────────────────────────────────────────────────────────
echo ""
log "═══════════════════════════════════════════════"
log " Kiosk setup complete!"
log " URL      : ${KIOSK_URL}"
log " User     : ${KIOSK_USER}"
log " Overlay  : read-only disk + ${TMPFS_SIZE} RAM cache"
log " Reboot resets all session data — disk is never written."
log "═══════════════════════════════════════════════"
warn "Optional: run 'ufw delete allow 22/tcp' to close SSH after setup."
warn "To update the system use: sudo bash readonly_toggle.sh"
echo ""
read -r -p "Reboot now? [y/N] " ans
[[ ${ans,,} == y ]] && reboot
