# Proyek: Whyred Linux

Dokumentasi teknis lengkap untuk mem-boot Linux di Xiaomi Redmi Note 5
(`xiaomi-whyred`, Qualcomm `sdm660`, Snapdragon 636).

---

## 1. Ruang lingkup

Proyek ini menghasilkan dua image Linux yang bisa di-flash dari recovery untuk
whyred, keduanya memakai ulang kernel dan dukungan perangkat postmarketOS (pmOS):

1. **Nura / postmarketOS** — berbasis Alpine, UI mobile SXMO (sway), dibangun
   dengan `pmbootstrap`.
2. **Debian XFCE** — rootfs Debian bookworm arm64 + desktop XFCE4, dibangun
   dengan `debootstrap` dan kernel pmOS.

Keduanya dikemas sebagai ZIP recovery Android dan di-flash dari **OrangeFox
recovery**. Tidak butuh alur fastboot dari PC; ZIP bersifat mandiri.

---

## 2. Perangkat target

| Properti | Nilai |
|----------|-------|
| Perangkat | `xiaomi-whyred` (Redmi Note 5 / Note 5 Pro global) |
| SoC | Qualcomm Snapdragon 636 (`sdm660`) |
| Kernel | `7.2.15-sdm660` (postmarketOS / Nura) |
| DTB panel | `tianma` (default), varian lain bisa dipilih |
| Partisi boot | `/dev/block/bootdevice/by-name/boot` |
| Kandidat root | `system`, `userdata`, `mmcblk0p61` |
| Recovery | OrangeFox (ramdisk writable) |
| User | `user` uid `10000`, password `147147`, sudo NOPASSWD |

Catatan partisi:

- Partisi **system** dipakai untuk rootfs Debian sejak **v8**. Ukurannya
  ~2–3 GB, tidak di-mount OrangeFox secara default, dan bukan data pengguna.
- Installer pmOS sendiri justru mempartisi ulang `mmcblk0p61` menjadi
  sub-partisi GPT (`p1` boot, `p2` root) dan memetakannya dengan `kpartx` +
  `dm-mod`.
- `userdata` (`/data`) di-mount oleh OrangeFox saat flashing, itulah sebabnya
  `mkfs.ext4` di partisi itu sebelumnya gagal dengan *"userdata is mounted"*.

Remote: `https://github.com/Dmr255/pmos-whyred` (repo build), file yang
di-track (sebelum repo dokumentasi ini): `.github/workflows/build.yml`,
`.github/workflows/debian.yml`, `debian-build.sh`.

---

## 3. Pipeline build — Nura / postmarketOS (`.github/workflows/build.yml`)

- Runner: `ubuntu-24.04`, timeout 360 menit, `permissions: contents: write`.
- Build terjadi di dalam `docker run --privileged alpine:latest`.
- Clone `https://gitlab.postmarketos.org/postmarketOS/pmbootstrap.git` dan
  `https://gitlab.nura.eco/nura/pmaports.git`.
- Work dir `/work/pmos-work`, config `pmbootstrap_v3.cfg`, channel `edge`,
  device `xiaomi-whyred`, user `user`.

Input (`workflow_dispatch`): `ui` (default `sxmo-de-sway`), `channel` (`edge`),
`dtb_variant` (`tianma`), `marker` (`sxmo-1`).

Patch yang diterapkan sebelum build:

- `deviceinfo`: DTB panel → `qcom/sdm636-xiaomi-whyred-<varian>`;
  tambah `deviceinfo_zram_swap_pct="60"`.
- Config kernel (`config-postmarketos-qcom-sdm660.aarch64`):
  - `ARM_QCOM_CPUFREQ_NVMEM=y`, `ARM_QCOM_CPUFREQ_HW=y`
  - `USB_OTG=y`, `USB_GADGET=y`, `USB_CONFIGFS=y`,
    `USB_CONFIGFS_F_FS=y`, `USB_GADGET_FS=y`
  - `SND_SOC_QCOM=y`, `SND_SOC_WCD9341=y`, `SND_SOC_WCD9335=y`,
    `SND_SOC_QCOM_WCD9341=y`, `SND_SOC_QCOM_WCD9335=y`, `SND_SOC_QCOM_SMD=y`
- Tambahan `package()` di `APKBUILD`:
  - `/etc/profile.d/keyboard.sh`: `XKB_DEFAULT_LAYOUT=us`,
    `XKB_DEFAULT_MODEL=pc105`, `SXMO_KEYBOARD=wvkbd-mobintl`,
    `MESA_LOADER_DRIVER_OVERRIDE=msm`, `GALLIUM_DRIVER=freedreno`,
    unset `LIBGL_ALWAYS_SOFTWARE`, extend `XDG_DATA_DIRS`.
  - Hook default SXMO: hook start membuka `sxmo_keyboard.sh`, hook apps
    menambah entri Terminal (`foot`).
- Tweaks rootfs setelah build:
  - `/etc/xdg/kwinrc`: compositing aktif, `OpenGLIsUnsafe=false`, blur/shadow
    nonaktif.
  - `/etc/xdg/kdeglobals`: `AnimationSpeed=0`.
  - Hapus autostart: baloo, akonadi, kwalletd5, krunner.
  - Set governor CPU ke `performance`.
- Install: `pmbootstrap --details-to-stdout install --android-recovery-zip
  --password 147147 --no-firewall --add xkeyboard-config --add font-noto
  --add ttf-dejavu --add htop --add firefox`.
- Output: `pmos-whyred.zip` disalin dari android-recovery-installer pmOS.
- Publish: tag `pmos-whyred-<marker>-<timestampUTC>`, judul rilis
  "Nura/pmOS whyred <marker> (<ui>)".

---

## 4. Pipeline build — Debian XFCE (`.github/workflows/debian.yml`)

- Runner: `ubuntu-24.04`, timeout 360 menit, `permissions: contents: write`.
- Env: `GH_TOKEN=${{ secrets.GITHUB_TOKEN }}`, `BUILD_NO=<input>`.
- Satu langkah: `bash debian-build.sh`.
- Input: `build_no` (default `5`) — tampil sebagai `BUILD <n>` di log installer.

### `debian-build.sh`

1. `apt-get install debootstrap qemu-user-static binfmt-support e2fsprogs zip
   unzip python3`; daftarkan binfmt dengan
   `docker run --rm --privileged multiarch/qemu-user-static --reset -p yes`.
2. Unduh rilis pmOS `pmos-whyred-202611290906` (aset `*.zip`) dari
   `Dmr255/pmos-whyred`; ekstrak ke `/tmp/pmos` (tanpa `rootfs.tar.gz`);
   ekstrak `rootfs.tar.gz` ke `/tmp/pmosroot`.
3. `debootstrap --foreign --arch=arm64 bookworm /tmp/debian
   http://deb.debian.org/debian`; salin `qemu-aarch64-static`; tulis
   `policy-rc.d` = `exit 101`; jalankan `debootstrap --second-stage`.
4. Tulis `sources.list` (bookworm + updates + security) dan pasang:
   `xfce4 dbus-x11 fontconfig fonts-dejavu-core fonts-liberation xfonts-base
   xfonts-75dpi sudo openssh-server busybox-static kmod udev locales nano`.
5. Buat user `user` (uid 10000, bash, pw `147147`, grup
   `sudo,audio,video,input`, sudoers NOPASSWD). Hostname `debian-whyred`,
   locale `en_US.UTF-8`.
6. Salin modul kernel dan firmware dari `/tmp/pmosroot` ke rootfs Debian.
7. **Repack boot.img** (`/tmp/mkboot.py`):
   - Parse header boot Android (`<8I` di offset 8): kernel, ramdisk, second,
     tags, page size.
   - Ekstrak kernel dan DTB dari `boot.img` pmOS.
   - Bangun initramfs `cpio`/`gzip` minimal berisi busybox dan `/init` ini:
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
   - Rakit ulang `boot.img` dengan kernel + DTB asli dan ramdisk baru.
8. Tar rootfs Debian ke `/tmp/pmos/rootfs.tar.gz`.
9. Bangun ZIP recovery di `/tmp/debzip`:
   - `META-INF/com/google/android/update-binary` (kustom, lihat bawah)
   - `boot.img`
   - `rootfs.tar.gz`
   - `chroot/` (toolset installer pmOS: busybox, mkfs.ext4, tar, kpartx,
     parted, cryptsetup, lib musl, `install_options`, dll.)
   - `BUILD.txt` = `Debian whyred BUILD <build_no>` (penanda build)
10. `zip` → `/tmp/debian-whyred-v<build_no>.zip`.
11. `gh release create debian-whyred-v<build_no>` dengan judul
    "Debian XFCE whyred".

### `update-binary` (jalan di recovery)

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
ui_print "Formatting userdata..."   # hanya label; target sebenarnya `system`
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

`BUILD_NO` disuntikkan saat build dengan
`sed -i "s/__BUILD__/${BUILD_NO}/"` karena heredoc-nya di-quote sehingga tidak
bisa mengekspansi variabel shell di dalam recovery.

---

## 5. Alur boot (Debian)

```
Flash ZIP OrangeFox
  └─ update-binary
       ├─ dd boot.img  → partisi boot
       ├─ mkfs.ext4    → partisi system (label debian_root)
       └─ tar rootfs   → partisi system
reboot
  └─ header boot Android → kernel + initramfs baru
       └─ /init (busybox)
            ├─ mount proc/sys/dev
            ├─ mount system (fallback userdata, mmcblk0p61)
            ├─ tulis /tmp/boot-debug.log + dmesg ke rootfs
            └─ switch_root → /sbin/init (systemd/XFCE)
```

---

## 6. Riwayat pengembangan / log bug

Transkrip mentah diarsipkan di [`../docs/session-log.md`](../docs/session-log.md).
Milestone penting:

### postmarketOS / SXMO
- Kernel `7.2.15-sdm660`, image SXMO Sway boot dan UI jalan.
- **Masalah rendering font** masih ada: sudah pasang `font-noto` +
  `ttf-dejavu`, tambah `fc-cache` saat boot, matikan compositing XFCE — pengguna
  tetap melaporkan tidak ada teks. Akar masalah **belum ditemukan**.
- Tambah zram 60%, OTG/gadget/configfs, config codec audio, optimasi KWin/KDE,
  governor performance, matikan service KDE berat.

### Iterasi installer Debian XFCE
| Build | Masalah | Perbaikan |
|-------|---------|-----------|
| v5 | `mkfs.ext4: No such file or directory` | binary musl butuh interpreter `/lib/ld-musl-aarch64.so.1`; salin ke `/lib/` |
| v6 | loader terpasang, lalu `userdata is mounted` | userdata (`/data`) di-mount OrangeFox |
| v7 | praktiknya masih "userdata is mounted" | terkonfirmasi salah target partisi |
| v8 | target rootfs dipindah dari `userdata` ke **`system`** | hindari partisi ter-mount + data pengguna aman; flash terverifikasi |

Akar masalah error v5: binary installer pmOS di-link ke musl dengan
`PT_INTERP=/lib/ld-musl-aarch64.so.1`, yang tidak ada di ramdisk OrangeFox.
`LD_LIBRARY_PATH` saja tidak bisa memenuhi `PT_INTERP`; loader harus ada di path
absolut. Menulis ke `/lib` (ramdisk writable) menyelesaikan masalah `mkfs.ext4`
dan `tar`.

`install_options` installer pmOS:
```
KERNEL_PARTLABEL='boot'
INITFS_PARTLABEL='RECOVERY'
SYSTEM_PARTLABEL='userdata'
INSTALL_PARTITION='system'
FDE='false'
```
Ia membuat sub-partisi GPT di `mmcblk0p61` dan memetakannya lewat
`/dev/mapper/mmcblk0p61p1` (boot) dan `...p2` (root) memakai `kpartx` +
`dm-mod`. Initramfs Debian tidak membawa pemetaan ini, itulah sebabnya init
busybox kustom me-mount partisi `system` (atau `userdata`) mentah secara
langsung, bukan mengandalkan skema sub-partisi pmOS.

---

## 7. Rilis

- Rilis pmOS terakhir yang diketahui bekerja (dirujuk build Debian):
  `pmos-whyred-202611290906`.
- Build Debian (semua ZIP bisa di-flash):
  - v5: `.../releases/download/debian-whyred-v5/debian-whyred-v5.zip`
  - v6: `.../releases/download/debian-whyred-v6/debian-whyred-v6.zip`
  - v8: `.../releases/download/debian-whyred-v8/debian-whyred-v8.zip` (~430 MB)

Template catatan rilis:
> Debian bookworm arm64 + XFCE4, kernel pmOS 7.2.15-sdm660. Flash dari
> OrangeFox. User: user / 147147.

---

## 8. Pertanyaan terbuka / langkah berikutnya

1. **Verifikasi boot Debian (v8)** — flash v8, cek `/tmp/debian-install.log`
   untuk `BUILD 8`, lalu cek `/tmp/boot-debug.log` di partisi system untuk
   `root_mount=1`, dan pastikan `switch_root` masuk ke Debian.
2. **Rendering font pmOS** — diagnosis kenapa teks tidak muncul (cache
   fontconfig, DPI, mesa/freedreno, stack font SXMO/Wayland). Probe kandidat:
   `fc-list`, `fc-match`, bandingkan log SXMO, coba backend font lain.
3. **Rotasi token GitHub yang bocor** — lihat bagian keamanan; PAT yang
   terekspos harus dicabut dan token baru didapat lewat `gh auth login`.
4. Opsional: satukan kedua pipeline/dokumentasi di bawah repo ini.

---

## 9. Keamanan

- Sebuah personal access token GitHub pernah ditempel di sesi pengembangan dan
  ada di riwayat mentah. Token itu sudah diganti dengan
  `<REDACTED_LEAKED_TOKEN>` di `docs/session-log.md`.
- **Cabut/rotasi** token tersebut di GitHub sekarang jika masih valid.
- Auth CI memakai `${{ secrets.GITHUB_TOKEN }}` yang scoped ke repo; tidak ada
  PAT yang dibutuhkan di file workflow.
- Jangan pernah commit token asli; pakai secret repositori.
