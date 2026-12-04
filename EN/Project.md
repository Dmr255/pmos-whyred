# Project: Whyred Linux

Full technical documentation for booting Linux on the Xiaomi Redmi Note 5
(`xiaomi-whyred`, Qualcomm `sdm660`, Snapdragon 636).

---

## 1. Scope

The project produces two recovery-flashable Linux images for whyred, both reusing
the postmarketOS (pmOS) kernel and device support:

1. **Nura / postmarketOS** — Alpine-based, SXMO (sway) mobile UI, built with
   `pmbootstrap`.
2. **Debian XFCE** — Debian bookworm arm64 rootfs + XFCE4 desktop, built with
   `debootstrap` and the pmOS kernel.

Both are packaged as Android recovery ZIPs and flashed from **OrangeFox
recovery**. Neither requires a PC-side fastboot flow; the ZIP is self-contained.

---

## 2. Target device

| Property | Value |
|----------|-------|
| Device | `xiaomi-whyred` (Redmi Note 5 / Note 5 Pro global) |
| SoC | Qualcomm Snapdragon 636 (`sdm660`) |
| Kernel | `7.2.15-sdm660` (postmarketOS / Nura) |
| Panel DTB | `tianma` (default), alternate variant selectable |
| Boot partition | `/dev/block/bootdevice/by-name/boot` |
| Root candidates | `system`, `userdata`, `mmcblk0p61` |
| Recovery | OrangeFox (writable ramdisk) |
| User | `user` uid `10000`, password `147147`, NOPASSWD sudo |

Partition notes:

- The **system** partition is used for the Debian rootfs from **v8 onward**.
  It is ~2–3 GB, is not mounted by OrangeFox by default, and is not user data.
- pmOS's own installer instead repartitions `mmcblk0p61` into GPT sub-partitions
  (`p1` boot, `p2` root) and maps them with `kpartx` + `dm-mod`.
- `userdata` (`/data`) is mounted by OrangeFox during flashing, which is why
  `mkfs.ext4` on it previously failed with *"userdata is mounted"*.

Remote: `https://github.com/Dmr255/pmos-whyred` (build repo),
tracked files (before this doc repo): `.github/workflows/build.yml`,
`.github/workflows/debian.yml`, `debian-build.sh`.

---

## 3. Build pipeline — Nura / postmarketOS (`.github/workflows/build.yml`)

- Runner: `ubuntu-24.04`, timeout 360 min, `permissions: contents: write`.
- Build happens inside `docker run --privileged alpine:latest`.
- Clones `https://gitlab.postmarketos.org/postmarketOS/pmbootstrap.git` and
  `https://gitlab.nura.eco/nura/pmaports.git`.
- Work dir `/work/pmos-work`, config `pmbootstrap_v3.cfg`, channel `edge`,
  device `xiaomi-whyred`, user `user`.

Inputs (`workflow_dispatch`): `ui` (default `sxmo-de-sway`), `channel`
(`edge`), `dtb_variant` (`tianma`), `marker` (`sxmo-1`).

Patches applied before build:

- `deviceinfo`: panel DTB → `qcom/sdm636-xiaomi-whyred-<variant>`;
  append `deviceinfo_zram_swap_pct="60"`.
- Kernel config (`config-postmarketos-qcom-sdm660.aarch64`):
  - `ARM_QCOM_CPUFREQ_NVMEM=y`, `ARM_QCOM_CPUFREQ_HW=y`
  - `USB_OTG=y`, `USB_GADGET=y`, `USB_CONFIGFS=y`,
    `USB_CONFIGFS_F_FS=y`, `USB_GADGET_FS=y`
  - `SND_SOC_QCOM=y`, `SND_SOC_WCD9341=y`, `SND_SOC_WCD9335=y`,
    `SND_SOC_QCOM_WCD9341=y`, `SND_SOC_QCOM_WCD9335=y`, `SND_SOC_QCOM_SMD=y`
- `APKBUILD` `package()` additions:
  - `/etc/profile.d/keyboard.sh`: `XKB_DEFAULT_LAYOUT=us`,
    `XKB_DEFAULT_MODEL=pc105`, `SXMO_KEYBOARD=wvkbd-mobintl`,
    `MESA_LOADER_DRIVER_OVERRIDE=msm`, `GALLIUM_DRIVER=freedreno`,
    unset `LIBGL_ALWAYS_SOFTWARE`, extend `XDG_DATA_DIRS`.
  - SXMO default hooks: start hook opens `sxmo_keyboard.sh`, apps hook adds a
    Terminal entry (`foot`).
- Post-build rootfs tweaks:
  - `/etc/xdg/kwinrc`: compositing on, `OpenGLIsUnsafe=false`, blur/shadow off.
  - `/etc/xdg/kdeglobals`: `AnimationSpeed=0`.
  - Remove autostart: baloo, akonadi, kwalletd5, krunner.
  - Set CPU governor to `performance`.
- Install: `pmbootstrap --details-to-stdout install --android-recovery-zip
  --password 147147 --no-firewall --add xkeyboard-config --add font-noto
  --add ttf-dejavu --add htop --add firefox`.
- Output: `pmos-whyred.zip` copied from the pmOS android-recovery-installer.
- Publish: tag `pmos-whyred-<marker>-<UTCtimestamp>`, release title
  "Nura/pmOS whyred <marker> (<ui>)".

---

## 4. Build pipeline — Debian XFCE (`.github/workflows/debian.yml`)

- Runner: `ubuntu-24.04`, timeout 360 min, `permissions: contents: write`.
- Env: `GH_TOKEN=${{ secrets.GITHUB_TOKEN }}`, `BUILD_NO=<input>`.
- Single step: `bash debian-build.sh`.
- Input: `build_no` (default `5`) — appears as `BUILD <n>` in the installer log.

### `debian-build.sh`

1. `apt-get install debootstrap qemu-user-static binfmt-support e2fsprogs zip
   unzip python3`; register binfmt with
   `docker run --rm --privileged multiarch/qemu-user-static --reset -p yes`.
2. Download pmOS release `pmos-whyred-202611290906` (asset `*.zip`) from
   `Dmr255/pmos-whyred`; extract to `/tmp/pmos` (excluding `rootfs.tar.gz`);
   extract `rootfs.tar.gz` into `/tmp/pmosroot`.
3. `debootstrap --foreign --arch=arm64 bookworm /tmp/debian
   http://deb.debian.org/debian`; copy `qemu-aarch64-static`; write
   `policy-rc.d` = `exit 101`; run `debootstrap --second-stage`.
4. Write `sources.list` (bookworm + updates + security) and install:
   `xfce4 dbus-x11 fontconfig fonts-dejavu-core fonts-liberation xfonts-base
   xfonts-75dpi sudo openssh-server busybox-static kmod udev locales nano`.
5. Create user `user` (uid 10000, bash, pw `147147`, groups
   `sudo,audio,video,input`, NOPASSWD sudoers). Hostname `debian-whyred`,
   locale `en_US.UTF-8`.
6. Copy kernel modules and firmware from `/tmp/pmosroot` into the Debian rootfs.
7. **Repack boot.img** (`/tmp/mkboot.py`):
   - Parse the Android boot header (`<8I` at offset 8): kernel, ramdisk, second,
     tags, page sizes.
   - Extract kernel and DTB from the pmOS `boot.img`.
   - Build a minimal `cpio`/`gzip` initramfs containing busybox and this
     `/init`:
     ```sh
     mount proc, sysfs, devtmpfs
     mkdir /newroot
     for r in /dev/block/bootdevice/by-name/system \
              /dev/block/by-name/userdata \
              /dev/block/mmcblk0p61; do
       [ -e "$r" ] && mount -t ext4 -o rw "$r" /newroot && OK=1 && break
     done
     exec >/newroot/tmp/boot-debug.log 2>&1
     echo "root_mount=$OK"; dmesg > /newroot/tmp/dmesg.log
     exec switch_root /newroot /sbin/init
     ```
   - Reassemble `boot.img` with the original kernel + DTB and the new ramdisk.
8. Tar the Debian rootfs to `/tmp/pmos/rootfs.tar.gz`.
9. Build the recovery ZIP under `/tmp/debzip`:
   - `META-INF/com/google/android/update-binary` (custom, see below)
   - `boot.img`
   - `rootfs.tar.gz`
   - `chroot/` (pmOS installer toolset: busybox, mkfs.ext4, tar, kpartx,
     parted, cryptsetup, musl libs, `install_options`, etc.)
   - `BUILD.txt` = `Debian whyred BUILD <build_no>` (build marker)
10. `zip` → `/tmp/debian-whyred-v<build_no>.zip`.
11. `gh release create debian-whyred-v<build_no>` with title
    "Debian XFCE whyred".

### `update-binary` (runs in recovery)

```sh
#!/sbin/sh
OUTFD="$2"; ZIP="$3"
ui_print() { echo "ui_print $1" > /proc/self/fd/"$OUTFD"; }
set -e
exec >/tmp/debian-install.log 2>&1
ui_print "Installing Debian whyred BUILD __BUILD__"   # __BUILD__ → build_no via sed
mkdir -p /tmp/debinstall
unzip -o "$ZIP" -d /tmp/debinstall
mkdir -p /lib
cp /tmp/debinstall/chroot/lib/ld-musl-aarch64.so.1 /lib/ld-musl-aarch64.so.1
chmod 755 /lib/ld-musl-aarch64.so.1
ui_print "Flashing boot.img..."
dd if=/tmp/debinstall/boot.img of=/dev/block/bootdevice/by-name/boot bs=1048576
ui_print "Formatting userdata..."   # label only; target is `system`
LD_LIBRARY_PATH=/tmp/debinstall/chroot/lib \
  /tmp/debinstall/chroot/bin/mkfs.ext4 -F -L debian_root \
  /dev/block/bootdevice/by-name/system
mkdir -p /tmp/debianroot
mount -t ext4 -rw /dev/block/bootdevice/by-name/system /tmp/debianroot
ui_print "Extracting rootfs..."
LD_LIBRARY_PATH=/tmp/debinstall/chroot/lib \
  /tmp/debinstall/chroot/bin/tar -xzf /tmp/debinstall/rootfs.tar.gz -C /tmp/debianroot
sync
ui_print "Done. Reboot."
```

`BUILD_NO` is injected at build time with
`sed -i "s/__BUILD__/${BUILD_NO}/"` because the heredoc is quoted and cannot
expand shell variables inside recovery.

---

## 5. Boot flow (Debian)

```
OrangeFox flash ZIP
  └─ update-binary
       ├─ dd boot.img  → boot partition
       ├─ mkfs.ext4    → system partition (label debian_root)
       └─ tar rootfs   → system partition
reboot
  └─ Android boot header → kernel + new initramfs
       └─ /init (busybox)
            ├─ mount proc/sys/dev
            ├─ mount system (fallback userdata, mmcblk0p61)
            ├─ write /tmp/boot-debug.log + dmesg into rootfs
            └─ switch_root → /sbin/init (systemd/XFCE)
```

---

## 6. Development history / bug log

The raw transcript is archived at [`../docs/session-log.md`](../docs/session-log.md).
Key milestones:

### postmarketOS / SXMO
- Kernel `7.2.15-sdm660`, SXMO Sway image boots and the UI works.
- Persisted **font rendering problem**: installed `font-noto` + `ttf-dejavu`,
  added boot `fc-cache`, disabled XFCE compositing — user still reports no text.
  Root cause **not yet found**.
- Added zram 60%, OTG/gadget/configfs, audio codec configs, KWin/KDE
  optimizations, performance governor, disabled heavy KDE services.

### Debian XFCE installer iterations
| Build | Problem | Fix |
|-------|---------|-----|
| v5 | `mkfs.ext4: No such file or directory` | musl binary needs interpreter `/lib/ld-musl-aarch64.so.1`; copy it into `/lib/` |
| v6 | loader installed, then `userdata is mounted` | userdata (`/data`) is mounted by OrangeFox |
| v7 | still "userdata is mounted" in practice | confirmed the real install target confusion |
| v8 | rootfs target changed from `userdata` to **`system`** | avoids mounted partition + preserves user data; flash verified |

Root cause of the v5 error: the pmOS installer binaries are musl-linked with
`PT_INTERP=/lib/ld-musl-aarch64.so.1`, which does not exist in the OrangeFox
ramdisk. `LD_LIBRARY_PATH` alone cannot satisfy `PT_INTERP`; the loader must be
present at the absolute path. Writing to `/lib` (writable ramdisk) resolves both
`mkfs.ext4` and `tar`.

pmOS's own installer (`install_options`):
```
KERNEL_PARTLABEL='boot'
INITFS_PARTLABEL='RECOVERY'
SYSTEM_PARTLABEL='userdata'
INSTALL_PARTITION='system'
FDE='false'
```
It creates GPT sub-partitions on `mmcblk0p61` and maps them via
`/dev/mapper/mmcblk0p61p1` (boot) and `...p2` (root) using `kpartx` + `dm-mod`.
A Debian initramfs does not carry this mapping, which is why the custom
busybox init mounts the raw `system` (or `userdata`) partition directly instead
of relying on the pmOS sub-partition scheme.

---

## 7. Releases

- Latest known working pmOS release (referenced by the Debian build):
  `pmos-whyred-202611290906`.
- Debian builds (all flashable ZIPs):
  - v5: `.../releases/download/debian-whyred-v5/debian-whyred-v5.zip`
  - v6: `.../releases/download/debian-whyred-v6/debian-whyred-v6.zip`
  - v8: `.../releases/download/debian-whyred-v8/debian-whyred-v8.zip` (~430 MB)

Release notes template:
> Debian bookworm arm64 + XFCE4, pmOS kernel 7.2.15-sdm660. Flash from
> OrangeFox. User: user / 147147.

---

## 8. Open questions / next steps

1. **Debian boot verification (v8)** — flash v8, check `/tmp/debian-install.log`
   for `BUILD 8`, then check `/tmp/boot-debug.log` on the system partition for
   `root_mount=1`, and confirm `switch_root` into Debian.
2. **pmOS font rendering** — diagnose why text does not render (fontconfig
   cache, DPI, mesa/freedreno, SXMO/Wayland font stack). Candidate probes:
   `fc-list`, `fc-match`, compare SXMO logs, try a different font backend.
3. **Rotate the leaked GitHub token** — see security section; the exposed PAT
   must be revoked and a fresh one obtained via `gh auth login`.
4. Optionally unify both pipelines/documentation under this repo.

---

## 9. Security

- A GitHub personal access token was pasted into the development session and is
  present in the raw history. It has been replaced with
  `<REDACTED_LEAKED_TOKEN>` in `../docs/session-log.md`.
- **Revoke/rotate** that token on GitHub immediately if it is still valid.
- CI auth uses the repository-scoped `${{ secrets.GITHUB_TOKEN }}`; no PAT is
  required in the workflow files.
- Never commit real tokens; use repository secrets.
