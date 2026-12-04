# Whyred Linux

Linux untuk **Xiaomi Redmi Note 5** (`xiaomi-whyred`, Snapdragon 636 / `sdm660`).

Repositori ini menyimpan pipeline build dan dokumentasi yang dipakai untuk
mem-boot Linux asli di whyred dari **OrangeFox recovery**. Ada dua hasil build:

| Image | Basis | UI | Status |
|-------|-------|----|--------|
| **Nura / postmarketOS** | Alpine + kernel pmOS `7.2.15-sdm660` | Plasma Mobile (Wayland) | Boot, UI jalan; rendering font masih diselidiki |
| **Debian XFCE** | Debian bookworm arm64 + kernel pmOS | XFCE4 | Installer beres sampai v8, verifikasi boot sedang berjalan |

---

## Mulai cepat (pengguna akhir)

1. Unduh ZIP terbaru dari
   [Releases](https://github.com/Dmr255/pmos-whyred/releases).
2. Boot ke **OrangeFox recovery**.
3. Flash ZIP-nya (ini paket recovery `update-binary`).
4. Reboot.

Kredensial bawaan:

```
user: user
password: 147147
uid user: 10000 (sudo aktif, NOPASSWD)
```

> Installer Debian menulis root filesystem ke partisi **`system`** (v8+), bukan
> `userdata`, jadi penyimpanan internal kamu **tidak** terhapus. Image pmOS
> memakai installer pmOS sendiri dengan skema sub-partisi `kpartx`.

---

## Struktur repositori

```
Whyred_linux/
├── Readme.md                        # indeks utama (ID/EN)
├── EN/                              # dokumentasi bahasa Inggris
│   ├── Readme.md
│   └── Project.md
├── ID/                              # dokumentasi bahasa Indonesia
│   ├── Readme.md
│   └── Project.md
├── debian-build.sh                  # skrip build Debian XFCE (CI)
├── .github/workflows/
│   ├── build.yml                    # build + rilis Nura/pmOS (Plasma Mobile)
│   └── debian.yml                   # build + rilis Debian XFCE
└── docs/
    └── session-log.md               # arsip sesi pengembangan (token di-redact)
```

---

## Build

Kedua pipeline memakai GitHub Actions dan dijalankan manual
(`workflow_dispatch`).

### Nura / postmarketOS (Plasma Mobile)

`build.yml` — jalan di `ubuntu-24.04`, build di dalam container
`alpine:latest` memakai `pmbootstrap` terhadap `gitlab.nura.eco/nura/pmaports`.

Input:

| Input | Default | Arti |
|-------|---------|------|
| `ui` | `plasma-mobile` | Paket UI pmOS |
| `channel` | `edge` | Channel pmOS |
| `dtb_variant` | `tianma` | DTB panel (`tianma` / varian lain) |
| `marker` | `plasma-1` | Penanda tag rilis |

Yang dilakukan:

- Clone `pmbootstrap` dan `pmaports` Nura.
- Patch `deviceinfo` untuk DTB panel dan `deviceinfo_zram_swap_pct="60"`.
- Aktifkan opsi kernel: cpufreq NVMEM/HW, USB OTG/gadget/configfs, dan audio
  Qualcomm (`SND_SOC_QCOM`, WCD9341/WCD9335, SMD).
- Sisipkan env keyboard/grafis `/etc/profile.d`.
- Tambah konfigurasi optimasi KWin/KDE dan matikan baloo/akonadi/kwallet/krunner.
- Build `pmbootstrap install --android-recovery-zip --password 147147`.
- Rilis `pmos-whyred-<marker>-<timestamp>.zip`.

### Debian XFCE

`debian.yml` + `debian-build.sh` — `debootstrap` arm64 `bookworm`, memakai
ulang kernel/firmware/modul pmOS, memasang XFCE, lalu membungkus semuanya jadi
ZIP yang bisa di-flash dari recovery.

Input: `build_no` (penanda angka, tampil sebagai `BUILD <n>` di log installer).

`debian-build.sh` secara rinci:

1. Pasang dependensi build dan daftarkan binfmt `qemu-user-static`.
2. Unduh rilis pmOS `pmos-whyred-202611290906` dan ekstrak `rootfs.tar.gz`.
3. `debootstrap --foreign --arch=arm64 bookworm`, salin
   `qemu-aarch64-static`, matikan service dengan `policy-rc.d` (`exit 101`),
   jalankan `--second-stage`.
4. Pasang `xfce4`, `dbus-x11`, `fontconfig`, font DejaVu/Liberation, font X,
   `sudo`, `openssh-server`, `busybox-static`, `kmod`, `udev`, `locales`, `nano`.
5. Buat user `user` (uid 10000, pw `147147`, sudo NOPASSWD), hostname
   `debian-whyred`, `en_US.UTF-8`.
6. Salin modul kernel dan firmware dari rootfs pmOS.
7. Repack **boot.img** pmOS: ekstrak kernel + DTB, ganti initramfs dengan init
   busybox kecil yang me-mount root filesystem lalu `switch_root` ke
   `/sbin/init`.
8. Bangun ZIP recovery: `boot.img`, `rootfs.tar.gz`, toolset installer pmOS
   `chroot/`, dan `update-binary` kustom.
9. Unggah `debian-whyred-v<build_no>.zip`.

---

## Isi installer (ZIP Debian)

`update-binary` (jalan di OrangeFox):

```sh
# unzip payload
unzip -o "$ZIP" -d /tmp/debinstall
# pasang loader musl agar mkfs/tar bawaan bisa jalan
cp /tmp/debinstall/chroot/lib/ld-musl-aarch64.so.1 /lib/
# flash kernel/DTB/initramfs
dd if=/tmp/debinstall/boot.img of=/dev/block/bootdevice/by-name/boot bs=1048576
# format dan isi partisi SYSTEM (v8+)
mkfs.ext4 -F -L debian_root /dev/block/bootdevice/by-name/system
mount -t ext4 -rw /dev/block/bootdevice/by-name/system /tmp/debianroot
tar -xzf /tmp/debinstall/rootfs.tar.gz -C /tmp/debianroot
```

Init initramfs mencoba, berurutan:

```
/dev/block/bootdevice/by-name/system
/dev/block/by-name/userdata
/dev/block/mmcblk0p61
```

lalu menulis `/tmp/boot-debug.log` (plus `dmesg`) ke root yang ter-mount untuk
debugging.

---

## Masalah yang diketahui

- **Rendering font di image pmOS/Plasma Mobile** — font sudah terpasang (`font-noto`,
  `ttf-dejavu`) dan ada service `fc-cache` saat boot, tetapi pengguna melaporkan
  teks tetap tidak muncul. Belum ditemukan akar masalahnya.
- **Boot Debian** — installer sukses sejak v8; verifikasi boot di hardware asli
  adalah langkah berikutnya. Kegagalan sebelumnya: interpreter musl tidak ada,
  `userdata is mounted`, dan asumsi sub-partisi `kpartx`/`dm-mod` pmOS.
- **Dukungan recovery** — mengasumsikan OrangeFox dengan ramdisk yang writable
  dan symlink `/dev/block/bootdevice/by-name/*`.

Lihat [Project.md](Project.md) untuk riwayat build/debug lengkap dan
[`../docs/session-log.md`](../docs/session-log.md) untuk arsip sesi mentah.

---

## Catatan keamanan

Sebuah personal access token GitHub sempat terekspos saat pengembangan dan sudah
di-redact dari arsip log sesi. **Rotasi token apa pun yang muncul di log.** CI
hanya memakai `${{ secrets.GITHUB_TOKEN }}`.
