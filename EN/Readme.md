# Whyred Linux

Linux for the **Xiaomi Redmi Note 5** (`xiaomi-whyred`, Snapdragon 636 / `sdm660`).

This repo holds the build pipelines and documentation used to boot real Linux on
whyred from **OrangeFox recovery**. As of the headless conversion both images are
**terminal-only (`ui=none`)** — no GUI compositor, with a large TER16x32 kernel
framebuffer console on `tty1` and `consoleblank=0`:

| Image | Base | Console | Status |
|-------|------|---------|--------|
| **Nura / postmarketOS** | Alpine + pmOS kernel `7.2.15-sdm660` | fbcon `tty1`, TER16x32 | Headless; Wi-Fi + OTG services enabled |
| **Nura / postmarketOS + SXMO** | Alpine + pmOS kernel, `ui=sxmo-de-sway` | Sway-based SXMO + console fallback | Lightweight GUI variant (separate manual workflow) |
| **Debian headless** | Debian bookworm arm64 + pmOS kernel | fbcon `tty1`, agetty autologin | **Unsupported — still kernel-panics on device; workflow disabled** |

See [HEADLESS-AUDIT.md](../docs/HEADLESS-AUDIT.md) for the full root-cause list
and the post-flash verification checklist.

---

## Quick start (end user)

1. Download the latest ZIP from
   [Releases](https://github.com/Dmr255/pmos-whyred/releases).
2. Boot into **OrangeFox recovery**.
3. Flash the ZIP (it is a recovery-flashable `update-binary` package).
4. Reboot.

Default credentials:

```
user: user
password: 147147
user uid: 10000 (sudo enabled, NOPASSWD)
```

> The Debian installer writes the root filesystem to the **`system`** partition
> (v8+), not `userdata`, so your internal storage is **not** wiped. The pmOS
> image uses its own pmOS installer and `kpartx` sub-partition scheme.

---

## Repository layout

```
Whyred_linux/
├── Readme.md                        # index (EN/ID)
├── EN/                              # English docs
│   ├── Readme.md                    # this file
│   └── Project.md                   # full technical documentation
├── ID/                              # Indonesian docs
│   ├── Readme.md
│   └── Project.md
├── debian-build.sh                  # Debian XFCE build script (CI)
├── .github/workflows/
│   ├── build.yml                    # Nura/pmOS (Plasma Mobile) build + release
│   └── debian.yml                   # Debian XFCE build + release
└── docs/
    └── session-log.md               # archived development session (secrets redacted)
```

---

## Building

All builds are GitHub Actions only — no local compilation and no local kernel
tree. Pushing to `main` triggers the artifact workflows;
`workflow_dispatch` triggers the manual OrangeFox recovery-zip publisher.

| Workflow | Trigger | Output |
|---|---|---|
| `build-pmos-whyred.yml` | push + dispatch | `boot.img`, `rootfs.img`, device/kernel `.apk` via `upload-artifact@v4` |
| `build.yml` | dispatch | headless pmOS recovery ZIP + Release |
| `debian.yml` | push + dispatch | headless Debian recovery ZIP + artifact |

Each job first frees runner disk (`/usr/share/dotnet`, `/usr/local/lib/android`,
`/opt/ghc`) before pmbootstrap touches the kernel.

### Nura / postmarketOS (Plasma Mobile)

`build.yml` — runs on `ubuntu-24.04`, builds inside the `alpine:latest`
container using `pmbootstrap` against `gitlab.nura.eco/nura/pmaports`.

Inputs:

| Input | Default | Meaning |
|-------|---------|---------|
| `ui` | `plasma-mobile` | pmOS UI package |
| `channel` | `edge` | pmOS channel |
| `dtb_variant` | `tianma` | Panel DTB (`tianma` / alternative panel) |
| `marker` | `plasma-1` | Release tag marker |

What it does:

- Clones `pmbootstrap` and the Nura `pmaports`.
- Patches `deviceinfo` for the panel DTB and `deviceinfo_zram_swap_pct="60"`.
- Enables kernel options: cpufreq NVMEM/HW, USB OTG/gadget/configfs, and
  Qualcomm audio (`SND_SOC_QCOM`, WCD9341/WCD9335, SMD).
- Injects `/etc/profile.d` keyboard/graphics env.
- Drops KWin/KDE optimization config and disables baloo/akonadi/kwallet/krunner.
- Builds `pmbootstrap install --android-recovery-zip --password 147147`.
- Publishes `pmos-whyred-<marker>-<timestamp>.zip`.

### Debian XFCE

`debian.yml` + `debian-build.sh` — `debootstrap` arm64 `bookworm`, reuses the
pmOS kernel/firmware/modules, installs XFCE, and wraps everything into a
recovery-flashable ZIP.

Input: `build_no` (integer marker, shown as `BUILD <n>` in the installer log).

`debian-build.sh` in detail:

1. Installs build deps and registers `qemu-user-static` binfmt.
2. Downloads the pmOS release `pmos-whyred-202611290906` and extracts its
   `rootfs.tar.gz`.
3. `debootstrap --foreign --arch=arm64 bookworm`, copies
   `qemu-aarch64-static`, masks services with `policy-rc.d` (`exit 101`),
   runs `--second-stage`.
4. Installs `xfce4`, `dbus-x11`, `fontconfig`, DejaVu/Liberation fonts, X fonts,
   `sudo`, `openssh-server`, `busybox-static`, `kmod`, `udev`, `locales`, `nano`.
5. Creates user `user` (uid 10000, pw `147147`, NOPASSWD sudo), hostname
   `debian-whyred`, `en_US.UTF-8`.
6. Copies kernel modules and firmware from the pmOS rootfs.
7. Repacks the pmOS **boot.img**: extracts kernel + DTB, replaces the initramfs
   with a tiny busybox init that mounts the root filesystem and `switch_root`s
   to `/sbin/init`.
8. Builds the recovery ZIP: `boot.img`, `rootfs.tar.gz`, the pmOS installer
   `chroot/` tools, and a custom `update-binary`.
9. Uploads `debian-whyred-v<build_no>.zip`.

---

## Installer internals (Debian ZIP)

`update-binary` (runs in OrangeFox):

```sh
# unzip payload
unzip -o "$ZIP" -d /tmp/debinstall
# install the musl loader so the bundled mkfs/tar can run
cp /tmp/debinstall/chroot/lib/ld-musl-aarch64.so.1 /lib/
# flash kernel/DTB/initramfs
dd if=/tmp/debinstall/boot.img of=/dev/block/bootdevice/by-name/boot bs=1048576
# format and populate the SYSTEM partition (v8+)
mkfs.ext4 -F -L debian_root /dev/block/bootdevice/by-name/system
mount -t ext4 -rw /dev/block/bootdevice/by-name/system /tmp/debianroot
tar -xzf /tmp/debinstall/rootfs.tar.gz -C /tmp/debianroot
```

The initramfs init tries, in order:

```
/dev/block/bootdevice/by-name/system
/dev/block/by-name/userdata
/dev/block/mmcblk0p61
```

and writes `/tmp/boot-debug.log` (plus `dmesg`) into the mounted root for
debugging.

---

## Known issues

- ~~**Font rendering on the pmOS/Plasma Mobile image**~~ — resolved by removing
  the GUI stack entirely. The old symptom was mostly the kernel's 8x16 `fbcon`
  font on a 1080x2160 panel; the new images force `CONFIG_FONTS=y` +
  `CONFIG_FONT_TER16x32=y` and `fbcon=font:TER16x32`.
- **Debian boot** — the installer succeeds since v8; boot verification on real
  hardware is the remaining step. Earlier failures: missing musl interpreter,
  `userdata is mounted`, and pmOS `kpartx`/`dm-mod` sub-partition assumptions.
- **Recovery support** — assumes OrangeFox with a writable ramdisk and
  `/dev/block/bootdevice/by-name/*` symlinks.

See [Project.md](Project.md) for the full build/debug history and
[`../docs/session-log.md`](../docs/session-log.md) for the raw session archive.

---

## Security note

A GitHub personal access token was exposed during development and has been
redacted from the archived session log. **Rotate any token that appeared in the
logs.** CI uses `${{ secrets.GITHUB_TOKEN }}` only.
