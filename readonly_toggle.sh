#!/usr/bin/env bash
# =============================================================================
# readonly_toggle.sh — Enable or disable overlayroot (read-only kiosk mode)
#
# Usage:
#   sudo bash readonly_toggle.sh           # auto-detect and toggle
#   sudo bash readonly_toggle.sh enable    # force enable
#   sudo bash readonly_toggle.sh disable   # force disable (for maintenance)
#
# After disabling: reboot → make changes → run again to re-enable → reboot
# =============================================================================

set -euo pipefail

G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; N='\033[0m'
log()  { echo -e "${G}[+]${N} $*"; }
warn() { echo -e "${Y}[!]${N} $*"; }
die()  { echo -e "${R}[-]${N} $*" >&2; exit 1; }

[[ $EUID -ne 0 ]] && die "Run as root"

GRUB_CFG=/etc/default/grub

# ─── Detect current state ────────────────────────────────────────────────────
currently_enabled() {
    grep -q "overlayroot" "$GRUB_CFG" 2>/dev/null
}

# ─── Determine action ────────────────────────────────────────────────────────
ACTION="${1:-}"
if [[ -z "$ACTION" ]]; then
    if currently_enabled; then
        ACTION=disable
    else
        ACTION=enable
    fi
fi

# ─── Check if currently running under overlay ────────────────────────────────
running_under_overlay() {
    mount | grep -q "overlay on / "
}

# =============================================================================
case "$ACTION" in

# ─── DISABLE — make disk writable (for maintenance / updates) ────────────────
disable)
    if ! currently_enabled; then
        warn "Overlay is already disabled."
        exit 0
    fi

    if running_under_overlay; then
        warn "System is currently running under overlay (RAM cache)."
        warn "Changes made now are in RAM only and will be lost on reboot."
        warn ""
        warn "Disabling overlay in GRUB so the NEXT reboot writes to disk."
    fi

    log "Disabling overlayroot in GRUB..."
    sed -i 's/ overlayroot[^ "]*//g' "$GRUB_CFG"
    update-grub

    log "Rebuilding initramfs..."
    update-initramfs -u -k all 2>&1 | tail -3

    echo ""
    log "══════════════════════════════════════════════════════"
    log " Read-only mode DISABLED."
    log " After reboot the disk is fully writable."
    log " Make your changes, then re-enable with:"
    log "   sudo bash readonly_toggle.sh enable"
    log "══════════════════════════════════════════════════════"
    echo ""
    read -r -p "Reboot now into writable mode? [y/N] " ans
    [[ ${ans,,} == y ]] && reboot
    ;;

# ─── ENABLE — lock disk back to read-only ────────────────────────────────────
enable)
    if currently_enabled; then
        warn "Overlay is already enabled."
        exit 0
    fi

    if running_under_overlay; then
        die "Cannot enable overlay while running under overlay. Reboot first."
    fi

    TMPFS_SIZE="${OVERLAYROOT_TMPFS_SIZE:-512M}"

    log "Enabling overlayroot in GRUB (tmpfs size: ${TMPFS_SIZE})..."
    # Strip any stale entries, then inject
    sed -i 's/ overlayroot[^ "]*//g' "$GRUB_CFG"
    sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=\"\(.*\)\"|GRUB_CMDLINE_LINUX_DEFAULT=\"\1 overlayroot overlayroot.tmpfs=${TMPFS_SIZE}\"|" \
        "$GRUB_CFG"
    update-grub

    log "Rebuilding initramfs..."
    update-initramfs -u -k all 2>&1 | tail -3

    echo ""
    log "══════════════════════════════════════════════════════"
    log " Read-only mode ENABLED."
    log " After reboot: disk is read-only, writes go to RAM."
    log " All session data is wiped on every reboot."
    log "══════════════════════════════════════════════════════"
    echo ""
    read -r -p "Reboot now into read-only kiosk mode? [y/N] " ans
    [[ ${ans,,} == y ]] && reboot
    ;;

*)
    die "Unknown action: $ACTION. Use: enable | disable"
    ;;
esac
