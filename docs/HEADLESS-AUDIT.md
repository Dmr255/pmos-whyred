# Headless CLI conversion — audit and patch record

## Phase 1 — Repository audit / architecture detection

| Item | Finding |
|---|---|
| Repo contents | Build pipeline + docs only: `debian-build.sh`, `.github/workflows/{build,debian}.yml`, EN/ID docs. **No** `deviceinfo`, `APKBUILD`, kernel `defconfig`, `.dts/.dtsi`, init scripts or mkinitfs hooks are checked in here. |
| Where device config really lives | `https://gitlab.nura.eco/nura/pmaports` (`device/testing/device-xiaomi-whyred`, `device/testing/linux-postmarketos-qcom-sdm660`), cloned on the Actions runner. Therefore every device-level fix is applied as a **CI-time text patch** (`scripts/patch-pmaports.sh`), never by cloning kernel source locally. |
| Kernel | Mainline `7.2.15-sdm660` (Alpine clang), **not** a downstream 4.4/4.19 Android kernel. Confirmed from the upstream `config-postmarketos-qcom-sdm660.aarch64`. |
| Init system | Nura pmOS edge image shows `systemd[1]` and `.service` units in the session log; Debian bookworm is also systemd. OpenRC equivalents are shipped for vanilla postmarketOS, and a sysvinit `inittab` fallback for Debian. |
| flash method | pmOS: fastboot/recovery zip. Debian: custom OrangeFox `update-binary` writing rootfs to `by-name/system`. |

### Root causes / misconfigurations found

1. **GUI forced on:** `build.yml` default `ui=plasma-mobile`, KWin/kdeglobals tweaks, `firefox`, font packages, autostart pruning. `debian-build.sh` installed `xfce4 dbus-x11 xfonts-*`. Both conflict with terminal-only boot.
2. **Tiny console font:** upstream defconfig has `CONFIG_FRAMEBUFFER_CONSOLE=y` and `..._DETECT_PRIMARY=y` already, **but** `# CONFIG_FONTS is not set` and no `CONFIG_FONT_TER16x32=y`. On the 1080x2160 panel only 8x16 glyphs are available — this is the real cause of the reported "blank/unreadable font" symptom, not a fontconfig glyph problem in a compositor.
3. **No kernel cmdline:** `device-xiaomi-whyred/deviceinfo` has no cmdline entry, so `console=tty1 consoleblank=0 fbcon=font:TER16x32` was never passed and `tty1` could be absent/blanking.
4. **Nothing unblanks the panel:** with no compositor, Qualcomm `mdss_fb`/drm-msm fbdev can stay blank; no hook wrote `fb0/blank=0` or set backlight.
5. **Wi-Fi flags mismatch:** requested `CONFIG_WCNSS_CORE`, `CONFIG_CNSS`, `CONFIG_PRIMA_WLAN` are downstream-only and **do not exist** in this mainline kernel. The real stack is present but modular: `CFG80211=m`, `MAC80211=m`, `ATH10K=m`, `ATH10K_SNOC=m`, `QCOM_WCNSS_PIL=m`, `QCOM_WCNSS_CTRL=m`, `QCOM_Q6V5_WCSS=m`. No headless service brought `wlan0` up, and firmware symlinks for `/vendor/firmware` + `/etc/firmware` + `/lib/firmware/wlan/prima` were missing in the Debian rootfs.
6. **USB OTG:** nearly all requested host/dual-role flags are already `=y` upstream (`USB_DWC3`, `USB_DWC3_QCOM`, `USB_DWC3_DUAL_ROLE`, `XHCI`, `EHCI`, `EXTCON`, `EXTCON_USB_GPIO`, `USB_ROLE_SWITCH`, `TYPEC_QCOM_PMIC`, `USB_STORAGE`, `USB_HID`, `USB_NET_DRIVERS`) — only `USB_ACM`/`USB_SERIAL` were `=m`. No service prevented the default configfs gadget from pinning the controller to peripheral mode. `dr_mode="otg"` and `vbus-supply` live in the kernel DTS, which is outside this repo; fetching/patching it would require a full kernel source tree and was intentionally not done locally.
7. **Debian boot blocker:** the custom initramfs `/init` ended with `/bin/exec /bin/switch_root ...`. `/bin/exec` is not a BusyBox applet/symlink in that initramfs, so `switch_root` was never reached — a direct candidate for the earlier `Attempted to kill init!` panic. Replaced with the shell builtin `exec`.
8. **No disk cleanup and no artifacts:** runners have ~14 GB; no free-space step before pmbootstrap. Outputs went only to Releases, never `actions/upload-artifact@v4`.

## Phase 2–4 — Files added / changed

| File | Purpose |
|---|---|
| `.github/workflows/build-pmos-whyred.yml` | Manual CLI pipeline: free disk, pmbootstrap in Alpine runner, `ui=none`, local `device-*`/`linux-*` aport overlays copied into pmaports, forced device+kernel rebuild, recovery-zip output, `upload-artifact@v4` for zip/`boot.img`/`.apk`s. |
| `.github/workflows/build-pmos-whyred-sxmo.yml` | Same pipeline with `ui=sxmo-de-sway` (Sway — lightest pmOS GUI), keeping the tty1/TER16x32 console fallback. Manual trigger only. |
| `.github/workflows/build.yml` | Recovery-zip pipeline converted to headless (`ui=none`), disk cleanup, no KWin/font/firefox packages, shared patch scripts. |
| `.github/workflows/debian.yml` | Push + dispatch, disk cleanup, artifact upload for the headless Debian zip. |
| `scripts/patch-pmaports.sh` | CI-only text patcher: kernel config snippet, deviceinfo cmdline/zram, device APKBUILD headless deps + ships init scripts, kernel APKBUILD installs the panel DTB under the base name boot-deploy looks for. Skips downstream-only symbols. |
| `linux-postmarketos-qcom-sdm660/config.snippet` | fbcon + TER16x32, cfg80211/mac80211 built-in, ath10k/WCNSS, USB host/dual-role, VBUS regulator. |
| `device-xiaomi-whyred/deviceinfo.snippet` | `deviceinfo_kernel_cmdline_append="console=tty1 consoleblank=0 fbcon=font:TER16x32"`, zram 60%. Append form is used deliberately so pmOS's generated `root=`/`pmOS_*` args are not overwritten. `deviceinfo_dtb` stays at the base name; the kernel aport aliases the tianma DTB to it. |
| `rootfs/usr/bin/headless-console-apply` | Writes 0 to `fb*/blank` and max brightness to both `lcd-backlight` and `backlight` sysfs paths. |
| `rootfs/usr/bin/wifi-headless-start` | modprobe WCNSS/ath10k, wait for `wlan0`, `ip link up`, wpa_supplicant `-B`, dhcpcd → dhclient → udhcpc fallback. |
| `rootfs/usr/bin/usb-otg-host` | Unbinds any configfs gadget from its UDC and requests host role on writable `typec`/`usb_role` nodes. |
| `rootfs/etc/init.d/*`, `rootfs/etc/systemd/system/*` | OpenRC + systemd + getty@tty1 autologin units for console/Wi-Fi/USB helpers, plus `headless-timezone` (Asia/Jakarta + chrony restart). SXMO keyboard is enabled via the upstream hook override in `rootfs/etc/xdg/sxmo/default_hooks/` (`sxmo_keyboard.sh open`) and `rootfs/etc/profile.d/sxmo-keyboard.sh`. |
| `rootfs/etc/wpa_supplicant/wpa_supplicant.conf`, `rootfs/etc/profile.d/headless-cli.sh` | Headless Wi-Fi config and on-device CLI hints. (`/etc/issue` was removed: it conflicts with `postmarketos-release`.) |
| `scripts/install-rootfs-config.sh` | Injects `rootfs/` into any rootfs and enables services for systemd/OpenRC/sysvinit; removes stale GUI autostart artifacts. |
| `debian-build.sh` | XFCE/X fonts removed; CLI packages added; firmware symlinks; initramfs unblank + cmdline rewrite + `/bin/exec` fix; shared rootfs config installed; zip copied to workspace for artifact upload. |

## Phase 6 — Post-flash verification checklist

Run directly on `tty1` (or over SSH):

```sh
# 1. Console visible, not blanking
cat /sys/class/graphics/fb0/blank                 # expect 0
cat /proc/cmdline | tr ' ' '\n' | grep -E 'console=tty1|consoleblank|fbcon'
ps aux | grep '[a]getty'                          # agetty on tty1
stty -a | head -1                                 # TERM=linux

# 2. Kernel/driver health
dmesg | grep -iE 'fbcon|TER16|wcnss|ath10k|dwc3|xhci|extcon' | tail -40

# 3. Wi-Fi
ip link show wlan0                                # state UP
iw dev                                            # wlan0 ssid / interface
iw list | head -20
ps aux | grep '[w]pa_supplicant'
wpa_cli -i wlan0 status
ping -c 3 8.8.8.8

# 4. USB OTG host
lsusb                                             # attached OTG devices visible
dmesg | grep -iE 'dwc3.*host|xhci|usb-storage'
cat /sys/kernel/config/usb_gadget/*/UDC 2>/dev/null   # should be empty in host mode

# 5. Service/init state
rc-status -a 2>/dev/null || systemctl --no-pager status \
  headless-console wifi-headless usb-otg getty@tty1

# 6. Access safety net
ip addr                                           # USB RNDIS/ECM + wlan0 + eth0
ss -ltnp | grep ':22'                             # sshd listening
```
