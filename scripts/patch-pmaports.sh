#!/usr/bin/env bash
# Apply the headless-CLI / console / Wi-Fi / USB-OTG fixes to a freshly cloned
# pmaports tree. This script ONLY edits text files: no kernel is built here.
# All real compilation stays on the GitHub Actions runner via pmbootstrap.
set -euo pipefail

PMAPORTS="${1:?usage: patch-pmaports.sh /path/to/pmaports}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DTB_VARIANT="${DTB_VARIANT:-tianma}"

DEV="$PMAPORTS/device/testing/device-xiaomi-whyred"
KCFG="$PMAPORTS/device/testing/linux-postmarketos-qcom-sdm660/config-postmarketos-qcom-sdm660.aarch64"
DI="$DEV/deviceinfo"
APK="$DEV/APKBUILD"

[ -f "$DI" ] || { echo "missing deviceinfo: $DI" >&2; exit 1; }
[ -f "$KCFG" ] || { echo "missing kernel config: $KCFG" >&2; exit 1; }
[ -f "$APK" ] || { echo "missing APKBUILD: $APK" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Kernel config helper. Handles =y, =m and "# CONFIG_X is not set" forms.
# A line prefixed with '@' in the snippet is force-appended (for symbols that
# are known to mainline but absent from this particular generated defconfig).
# ---------------------------------------------------------------------------
set_kconfig() {
	key="$1"; val="$2"
	if grep -qE "^# ${key} is not set\$" "$KCFG"; then
		sed -i -E "s|^# ${key} is not set\$|${key}=${val}|" "$KCFG"
	elif grep -qE "^${key}=" "$KCFG"; then
		sed -i -E "s|^${key}=.*|${key}=${val}|" "$KCFG"
	elif grep -qE "^#?[[:space:]]*${key}([[:space:]]|=|\$)" "$KCFG"; then
		printf '%s=%s\n' "$key" "$val" >> "$KCFG"
	else
		# Downstream-only symbols (WCNSS_CORE / CNSS / PRIMA_WLAN) are expected
		# to be absent from the mainline sdm660 kernel. Do not invent them:
		# kconfig would silently drop them and --strict could complain.
		echo "SKIP (symbol absent from mainline kernel): $key"
	fi
}

force_kconfig() {
	key="$1"; val="$2"
	if grep -qE "^${key}=" "$KCFG"; then
		sed -i -E "s|^${key}=.*|${key}=${val}|" "$KCFG"
	else
		printf '%s=%s\n' "$key" "$val" >> "$KCFG"
	fi
}

while IFS= read -r line || [ -n "$line" ]; do
	case "$line" in
		''|'#'*) continue ;;
		'@'*)
			spec="${line#@}"
			force_kconfig "${spec%%=*}" "${spec#*=}"
			;;
		*=*)
			set_kconfig "${line%%=*}" "${line#*=}"
			;;
	esac
done < "$REPO/linux-postmarketos-qcom-sdm660/config.snippet"

# ---------------------------------------------------------------------------
# deviceinfo: non-blanking large-font console, zram.
# We use the *_append form so pmOS's generated root=/pmOS_* arguments are not
# clobbered (a full deviceinfo_kernel_cmdline= assignment would replace them).
# deviceinfo_dtb stays at qcom/sdm636-xiaomi-whyred: boot-deploy resolves that
# name, so the kernel aport below installs the panel DTB under that base name.
# ---------------------------------------------------------------------------
set_deviceinfo() {
	key="$1"; val="$2"
	if grep -qE "^${key}=" "$DI"; then
		sed -i -E "s|^${key}=.*|${key}=${val}|" "$DI"
	else
		printf '%s=%s\n' "$key" "$val" >> "$DI"
	fi
}
while IFS= read -r line || [ -n "$line" ]; do
	case "$line" in ''|'#'*) continue ;; *=*) set_deviceinfo "${line%%=*}" "${line#*=}" ;; esac
done < "$REPO/device-xiaomi-whyred/deviceinfo.snippet"

# ---------------------------------------------------------------------------
# device package: headless CLI dependencies + ship the init scripts/services
# as part of device-xiaomi-whyred so they are guaranteed to be inside the
# generated rootfs image (not just in the build chroot).
# ---------------------------------------------------------------------------
if ! grep -q 'wpa_supplicant' "$APK"; then
	sed -i '/^sha512sums=/i depends="$depends wpa_supplicant iw iproute2 dhcpcd usbutils tmux nano openssh kmod"' "$APK"
fi

rm -rf "$DEV/rootfs"
cp -a "$REPO/rootfs" "$DEV/rootfs"

# Modern pmOS builds the cmdline from /usr/lib/kernel-cmdline.d/*.conf, not
# from deviceinfo_kernel_cmdline_append. devicepkg_package installs this file
# automatically from the device aport source.
cat > "$DEV/kernel-cmdline.conf" <<'EOF'
console=tty1
consoleblank=0
fbcon=font:TER16x32
fbcon=map:0
EOF
SRCS="$(cd "$DEV" && find rootfs -type f | sort | tr '\n' ' ') kernel-cmdline.conf"
awk -v srcs="$SRCS" '
	/^source="/ { in_source=1 }
	in_source && !done && $0 == "\"" { print "\t" srcs; done=1 }
	{ print }
' "$APK" > "$APK.tmp" && mv "$APK.tmp" "$APK"

if ! grep -Fq 'cp -a "$startdir/rootfs/."' "$APK"; then
	awk '
		/^package\(\) \{/ && !done {
			print
			print "\tmkdir -p \"$pkgdir\""
			print "\tcp -a \"$startdir/rootfs/.\" \"$pkgdir/\""
			print "\tmkdir -p \"$pkgdir/etc/systemd/system/multi-user.target.wants\" \\"
			print "\t\t\"$pkgdir/etc/systemd/system/getty.target.wants\" \\"
			print "\t\t\"$pkgdir/etc/runlevels/default\""
			print "\tfor u in headless-console.service headless-console-late.service wifi-headless.service usb-otg.service sxmo-keyboard.service headless-timezone.service chrony.service; do \\"
			print "\t\tln -sf \"/etc/systemd/system/$u\" \"$pkgdir/etc/systemd/system/multi-user.target.wants/$u\"; \\"
			print "\tdone"
			print "\tln -sf /lib/systemd/system/getty@.service \"$pkgdir/etc/systemd/system/getty.target.wants/getty@tty1.service\""
			print "\tfor s in headless-console headless-console-late wifi-headless usb-otg sxmo-keyboard headless-timezone chronyd; do \\"
			print "\t\tln -sf \"/etc/init.d/$s\" \"$pkgdir/etc/runlevels/default/$s\"; \\"
			print "\tdone"
			done=1
			next
		}
		{ print }
	' "$APK" > "$APK.tmp" && mv "$APK.tmp" "$APK"
fi

# ---------------------------------------------------------------------------
# Kernel aport: mainline has sdm636-xiaomi-whyred-<panel>.dtb but boot-deploy
# asks for the base name. Install the chosen panel DTB under the base name too.
# ---------------------------------------------------------------------------
KAPK="$PMAPORTS/device/testing/linux-postmarketos-qcom-sdm660/APKBUILD"
if ! grep -Fq 'sdm636-xiaomi-whyred.dtb' "$KAPK"; then
	awk -v variant="$DTB_VARIANT" '
		/rm -r / && /dtbs-tmp/ && !done {
			print "\tcp \"$pkgdir/boot/dtbs/qcom/sdm636-xiaomi-whyred-" variant ".dtb\" \\"
			print "\t\t\"$pkgdir/boot/dtbs/qcom/sdm636-xiaomi-whyred.dtb\""
			done=1
		}
		{ print }
	' "$KAPK" > "$KAPK.tmp" && mv "$KAPK.tmp" "$KAPK"
fi

# ---------------------------------------------------------------------------
# Kernel DTS: whyred's mainline board DTS pins dwc3 to peripheral mode, which
# makes USB OTG host impossible regardless of kconfig. Flip it to otg during
# kernel prepare() (no separate patch file / checksum change needed).
# ---------------------------------------------------------------------------
if ! grep -Fq 'dr_mode = "otg"' "$KAPK"; then
	KAPK_PATH="$KAPK" python3 - <<'PY'
import os
p = os.environ["KAPK_PATH"]
s = open(p).read()
needle = '\tcp -v "$srcdir/config-$_flavor.$CARCH" "$builddir"/.config\n'
assert needle in s, "kernel prepare() cp line not found"
add = ('\tsed -i \'s/dr_mode = "peripheral"/dr_mode = "otg"/\' '
       '"$builddir/arch/arm64/boot/dts/qcom/sdm636-xiaomi-whyred-common.dtsi"\n')
s = s.replace(needle, needle + add, 1)
open(p, "w").write(s)
PY
fi

echo "patched: $DEV and $KCFG"
grep -E '^CONFIG_(FRAMEBUFFER_CONSOLE|FONTS|FONT_TER16x32|CFG80211|MAC80211|USB_DWC3|EXTCON_USB_GPIO|USB_ROLE_SWITCH)=' "$KCFG" || true
grep -E '^deviceinfo_(kernel_cmdline_append|dtb|zram_swap_pct)=' "$DI" || true
