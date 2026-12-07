#!/usr/bin/env bash
# Inject the headless CLI files into a pmbootstrap/Debian rootfs and enable
# the matching services for both OpenRC and systemd (and sysvinit inittab).
# Called on the GitHub Actions runner; never builds anything.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
ROOTFS="${1:?usage: install-rootfs-config.sh /path/to/rootfs}"

[ -d "$ROOTFS" ] || { echo "rootfs dir missing: $ROOTFS" >&2; exit 1; }

cp -a "$REPO/rootfs/." "$ROOTFS/"

chmod 755 "$ROOTFS"/usr/bin/headless-console-apply "$ROOTFS"/usr/bin/wifi-headless-start "$ROOTFS"/usr/bin/usb-otg-host 2>/dev/null || true
chmod 755 "$ROOTFS"/etc/init.d/* 2>/dev/null || true

# ---------------------------------------------------------------------------
# systemd enablement (Nura pmOS edge and Debian bookworm).
# ---------------------------------------------------------------------------
mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants" \
         "$ROOTFS/etc/systemd/system/getty.target.wants"
for u in headless-console.service headless-console-late.service wifi-headless.service usb-otg.service sxmo-keyboard.service headless-timezone.service chrony.service; do
	ln -sf "/etc/systemd/system/$u" "$ROOTFS/etc/systemd/system/multi-user.target.wants/$u"
done
ln -sf /lib/systemd/system/getty@.service \
	"$ROOTFS/etc/systemd/system/getty.target.wants/getty@tty1.service"

# ---------------------------------------------------------------------------
# OpenRC enablement (plain postmarketOS).
# ---------------------------------------------------------------------------
mkdir -p "$ROOTFS/etc/runlevels/default"
for s in headless-console headless-console-late wifi-headless usb-otg sxmo-keyboard headless-timezone chronyd; do
	ln -sf "/etc/init.d/$s" "$ROOTFS/etc/runlevels/default/$s"
done

# ---------------------------------------------------------------------------
# sysvinit fallback (Debian if systemd was not selected).
# ---------------------------------------------------------------------------
if [ -f "$ROOTFS/etc/inittab" ]; then
	grep -q '^tty1:' "$ROOTFS/etc/inittab" ||
		printf '%s\n' 'tty1::respawn:/sbin/agetty --autologin user --noclear 38400 tty1 linux' \
			>> "$ROOTFS/etc/inittab"
fi

# ---------------------------------------------------------------------------
# Belt-and-braces GUI removal: a ui=none build should not contain any of this,
# but remove leftovers so a stale rootfs can never start a display manager.
# ---------------------------------------------------------------------------
rm -rf "$ROOTFS/etc/xdg/autostart" \
       "$ROOTFS/etc/xdg/kwinrc" \
       "$ROOTFS/etc/xdg/kdeglobals" \
       "$ROOTFS/etc/systemd/system/display-manager.service" 2>/dev/null || true

echo "headless rootfs config installed into $ROOTFS"
