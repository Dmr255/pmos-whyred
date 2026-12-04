# Log Pengembangan Linux untuk Xiaomi Redmi Note 5 (`whyred`)

> Dokumen ini adalah **rekonstruksi naratif** dari sesi pengembangan, bukan transkrip mentah.
> Transkrip asli tetap tersimpan di riwayat git (commit sebelum penulisan ulang ini).
> Semua token/rahasia yang sempat bocor di log lama sudah diredaksi menjadi `<REDACTED_LEAKED_TOKEN>`.

## Metadata

| Item | Nilai |
|---|---|
| Session ID | `ses_de55f114affegNHOCNhIqzAKJ0` |
| Rentang waktu | 27 Nov 2026 01:31 – 30 Nov 2026 05:14 |
| Lingkungan kerja | Termux (aarch64, Android), `gh` CLI |
| Repo | `https://github.com/Dmr255/pmos-whyred` (public, branch `main`) |
| Device | `xiaomi-whyred` (Redmi Note 5), SoC Snapdragon 660 (sdm660) |
| Recovery | OrangeFox (flash ZIP / sideload) |
| Kernel | `7.2.15-sdm660` (mainline via postmarketOS) |
| Partisi root | `userdata` (percobaan awal) → `system` (v8) |

---

## 1. Ringkasan eksekutif

Tujuan proyek: menjalankan Linux desktop (bukan Android) di Redmi Note 5 `whyred`,
di-flash dari recovery OrangeFox tanpa PC.

Dua jalur dicoba:

1. **postmarketOS (pmOS)** — jalur resmi, dibangun lewat `pmbootstrap` di GitHub Actions.
   UI sempat diuji dengan XFCE4 lalu SXMO, dan akhirnya diganti ke **Plasma Mobile**
   (tweak KWin/KDE). Pada uji XFCE4/SXMO muncul gejala **huruf/angka di keyboard
   dan UI tidak tampil** (font blank).
2. **Debian 12 bookworm arm64 + XFCE4** — jalur custom: kernel + modul + firmware diambil dari
   pmOS, rootfs Debian dirakit dengan `debootstrap`, lalu dibungkus jadi ZIP installer recovery.

Status akhir sesi:
- pmOS: font blank **belum terpecahkan** (diduga masalah stack fontconfig/on-screen keyboard, bukan paket font).
- Debian: installer sudah melewati serangkaian bug (v5–v8). **v8 berhasil di-build** dan menulis rootfs
  ke partisi `system`; **verifikasi boot di perangkat belum dilakukan** pada akhir sesi.

---

## 2. Latar belakang & kendala utama

- `whyred` punya partisi `system` kecil dan `userdata` besar. pmOS memakai skema subpartisi
  GPT di dalam satu partisi (boot + root) yang dipetakan via `kpartx`/`device-mapper`.
- GPU Adreno di mainline masih **llvmpipe** (software rendering), jadi UI berat/lag; ini batasan
  yang diterima, bukan bug yang diperbaiki di sesi ini.
- Tanpa PC: semua build dilakukan di GitHub Actions, semua flash di perangkat via recovery.
- Debugging sangat bergantung pada log yang ditaruh di `/tmp` recovery atau di rootfs,
  karena layar bisa kernel panic.

---

## 3. Fase 1 — postmarketOS (XFCE4 → SXMO → Plasma Mobile) dan bug font

### 3.1 Pipeline build pmOS

Workflow `.github/workflows/build.yml` (ubuntu-24.04) menjalankan build di dalam container
`alpine:latest` dengan `pmbootstrap`:

- Sumber pmbootstrap: `gitlab.postmarketos.org/postmarketOS/pmbootstrap.git`
- Sumber pmaports: `gitlab.nura.eco/nura/pmaports.git`
- Work dir: `/work/pmos-work`
- Menambal `deviceinfo` (varian DTB, `deviceinfo_zram_swap_pct="60"`)
- Menambal kernel untuk cpufreq NVMEM/HW, USB OTG/gadget/configfs,
  audio `SND_SOC_QCOM`/`WCD9341`/`WCD9335`/`SMD`
- Menambah `/etc/profile.d/keyboard.sh` (layout XKB `us`/`pc105`,
  override driver Mesa `msm`/`freedreno`)
- Tweaking KWin/kdeglobals (Plasma Mobile), mematikan baloo/akonadi/kwallet/krunner
- Instalasi: `pmbootstrap --as-root install --android-recovery-zip --password 147147 \
  --no-firewall --add xkeyboard-config font-noto ttf-dejavu htop firefox`
- Release: `pmos-whyred-<marker>-<UTC>`

Build awal yang dipakai untuk uji font menginstal `postmarketos-ui-xfce4`
(terlihat di log: `postmarketos-ui-xfce4`, `xfwm4.xml`, `fc-cache.service`).
Setelah itu UI diganti ke SXMO/Sway, lalu ke **Plasma Mobile** dengan tweak
KWin/KDE; workflow `build.yml` sekarang default ke `ui=plasma-mobile`.

### 3.2 Percobaan perbaikan font (rilis `pmos-whyred-202611290830`)

Perubahan yang dicoba:
- Tambah `font-noto` + `ttf-dejavu` ke paket install.
- Tambah service boot `fc-cache.service` (`ExecStart=/usr/bin/fc-cache -f`).
- Matikan compositing XFCE (`xfwm4.xml`) untuk mengurangi beban llvmpipe.

Hasil: **font tetap kosong**. Log build menunjukkan `font-noto` tidak benar-benar masuk daftar
paket (hanya `ttf-dejavu` yang terpasang), sehingga font Latin minim.

### 3.3 Analisis kandidat penyebab

- Font terpasang tetapi cache/sesi user salah (`/var/cache/fontconfig` vs `~/.cache/fontconfig`).
- X11 **core fonts** (`xfonts-base`, `font-misc-misc`) tidak ada, sehingga sebagian widget Xlib blank.
- On-screen keyboard XFCE (mis. `onboard` berbasis WebKit) gagal render glyph di software rendering.
- `font-noto` adalah paket virtual/provider yang bisa ter-skip tanpa error.

Percobaan tambahan: rebuild pmOS dengan `xorg-fonts xfonts-base font-misc-misc font-liberation`.
Hasil: **masih sama** — huruf dan angka banyak yang tidak muncul.

### 3.4 Pesan boot yang dilaporkan user (dan artinya)

```
systemd[1]: Failed to link 'restrict_filesystems' LSM BPF program.
systemd[1]: init ... msm-modem-uim-selection.service ... non-existent unit ModemManager.service
rm14_i2c 0-0020: supply vdd not found, using dummy regulator
rm14_i2c 0-0020: deferred probe pending: (reason unknown)
... spi uevent ...
power_supply ...: uevent: failed to send synthetic uevent: -11
```

Kesimpulan: **tidak berhubungan dengan font**.
- BPF LSM: kernel tidak mendukung, systemd mengabaikan.
- ModemManager: peringatan dependency service modem.
- `rm14_i2c`/regulator: touchscreen tetap berfungsi.
- `uevent -11`: peringatan power supply, harmless.

### 3.5 Keputusan pindah ke Debian

Karena paket font sudah lengkap tetapi glyph tetap kosong, root cause dicurigai ada di
stack fontconfig/on-screen keyboard pmOS `edge`. Debian XFCE dianggap lebih mungkin
"langsung benar" karena otomatis membawa `fonts-dejavu-core`, `fontconfig-config`,
`xfonts-base`, dan locale lengkap.

Catatan yang disepakati:
- Tetap memakai kernel pmOS (jadi GPU tetap llvmpipe/lag).
- Image lebih besar.
- Build custom, **bukan** lewat `pmbootstrap`.

---

## 4. Fase 2 — Kelayakan GitHub Actions

Pertanyaan user: apakah spek GitHub Actions cukup untuk build Debian?

Jawaban/analisis saat itu:
- Runner public `ubuntu-24.04`: **4 vCPU, 16 GB RAM, ~14 GB disk**, batas job **6 jam**.
- `debootstrap arm64` + XFCE via QEMU: RAM < 2 GB, disk 2–3 GB → aman.
- Waktu `apt` di bawah `qemu-user`: sekitar **30–90 menit** → masih di bawah 6 jam.
- `boot.img` dirakit ulang dari kernel/DTB pmOS (cukup ganti ramdisk).
- Asset release dijaga < 2 GB/file (pakai `--no-install-recommends`, XFCE minimal).
- Risiko utama: **stabilitas runner** dan kompatibilitas modul kernel, bukan spek.

Keputusan user: **"gas build"**.

---

## 5. Fase 3 — Membangun Debian 12 XFCE arm64

### 5.1 Arsitektur build

File utama: `debian-build.sh`, dipanggil `.github/workflows/debian.yml`
(input `build_no`, default `5`, env `GH_TOKEN` + `BUILD_NO`).

Alur `debian-build.sh`:
1. Unduh release pmOS terbaru (`pmos-whyred-202611290906`) sebagai sumber kernel/modul/firmware.
2. `debootstrap --arch=arm64 bookworm` + `qemu-aarch64-static`.
3. `policy-rc.d` = `exit 101` agar service tidak start saat chroot.
4. Instal paket: `xfce4 dbus-x11 fontconfig fonts-dejavu-core fonts-liberation
   xfonts-base xfonts-75dpi sudo openssh-server busybox-static kmod udev locales nano`.
5. Buat user `user` (uid 10000, password `147147`), grup
   `sudo,audio,video,input`, sudo NOPASSWD.
6. Set hostname `debian-whyred`, locale `en_US.UTF-8`.
7. Salin modul kernel + firmware dari pmOS ke rootfs Debian.
8. `mkboot.py`: buka `boot.img` pmOS, ganti ramdisk dengan init BusyBox custom, repack.
9. Buat `rootfs.tar.gz`, rakit ZIP recovery, buat GitHub Release.

### 5.2 Initramfs custom (`/init`)

Init BusyBox harus mount partisi root lalu `switch_root` ke `/sbin/init` Debian.
Evolusi mount target mengikuti bug yang ditemukan (lihat §5.4).

Varian akhir (v8) mencoba berurutan:
```sh
for r in /dev/block/bootdevice/by-name/system \
         /dev/block/by-name/userdata \
         /dev/block/mmcblk0p61 ; do
  [ -e "$r" ] && mount -t ext4 -o rw "$r" /newroot && break
done
```
Lalu menulis debug:
```sh
mkdir -p /newroot/tmp
exec >/newroot/tmp/boot-debug.log 2>&1
set -x
echo "root_mount=$OK"
dmesg > /newroot/tmp/dmesg.log 2>/dev/null || true
exec /bin/switch_root /newroot /sbin/init
```

### 5.3 Installer (ZIP recovery)

Evolusi besar: awalnya memakai ulang installer pmOS (yang membuat subpartisi GPT +
`kpartx`), lalu **diganti total** dengan `update-binary` shell sendiri karena initramfs Debian
tidak bisa memetakan subpartisi tersebut.

`update-binary` final (ringkas):
```sh
#!/sbin/sh
OUTFD="$2"; ZIP="$3"
ui_print() { echo "ui_print $1" > /proc/self/fd/"$OUTFD"; }
set -e
exec >/tmp/debian-install.log 2>&1
ui_print "Installing Debian whyred BUILD __BUILD__"
mkdir -p /tmp/debinstall
unzip -o "$ZIP" -d /tmp/debinstall
mkdir -p /lib
cp /tmp/debinstall/chroot/lib/ld-musl-aarch64.so.1 /lib/ld-musl-aarch64.so.1
chmod 755 /lib/ld-musl-aarch64.so.1
dd if=/tmp/debinstall/boot.img of=/dev/block/bootdevice/by-name/boot bs=1048576
LD_LIBRARY_PATH=/tmp/debinstall/chroot/lib \
  /tmp/debinstall/chroot/bin/mkfs.ext4 -F -L debian_root \
  /dev/block/bootdevice/by-name/system
mkdir -p /tmp/debianroot
mount -t ext4 -rw /dev/block/bootdevice/by-name/system /tmp/debianroot
LD_LIBRARY_PATH=/tmp/debinstall/chroot/lib \
  /tmp/debinstall/chroot/bin/tar -xzf /tmp/debinstall/rootfs.tar.gz -C /tmp/debianroot
sync
ui_print "Done. Reboot."
```

ZIP membawa:
- `META-INF/com/google/android/update-binary`
- `boot.img`
- `rootfs.tar.gz`
- `chroot/` (toolset pmOS: `mkfs.ext4`, `tar`, `mkfs.ext2`, `kpartx`, `parted`,
  `busybox`, library musl, dll.)
- `BUILD.txt` (penanda nomor build)

### 5.4 Riwayat bug installer (urut)

| Tahap | Gejala | Penyebab | Perbaikan |
|---|---|---|---|
| Build Debian awal | `PermissionError: /tmp/debian/boot/boot.img` | `mkboot.py` dijalankan sebagai user biasa | `sudo python3 /tmp/mkboot.py` |
| Build berikutnya | `failed to run git: not a git repository` | `gh release create` tanpa `--repo` | tambah `--repo Dmr255/pmos-whyred` |
| Install pmOS-installer | `mkdir: can't create '/mnt/pmOS/home': File exists` | rootfs Debian sudah punya `/home`; installer pmOS mengasumsikan belum ada | hapus `/home` sebelum tar; buat dummy `/etc/apk/repositories` |
| Flash pertama | **Kernel panic** `Attempted to kill init! exitcode=0x00000100` | rootfs ditulis ke subpartisi `userdata` via `kpartx`, tetapi initramfs Debian tidak memuat `dm-mod`/`kpartx` → `switch_root` gagal | ganti total dengan installer sendiri; mount partisi langsung |
| Installer v1 | `dd: block size '1M': illegal number` | BusyBox `dd` tidak mendukung `bs=1M` | `bs=1048576` |
| Installer v2 | `mkfs.ext4: command not found` | `mkfs.ext4` tidak ada di PATH recovery | bawa `chroot/` dari pmOS ke dalam ZIP |
| Installer v3 | `/tmp/debinstall/chroot/bin/mkfs.ext4: No such file or directory` | binary musl butuh interpreter absolut `/lib/ld-musl-aarch64.so.1` | salin loader musl ke `/lib/` sebelum eksekusi |
| Installer v4 | `userdata is mounted; will not make a filesystem here!` | OrangeFox memount `/data` → `userdata` | coba `umount /data` + `umount userdata` |
| v5 | (sama seperti v3) | loader musl belum disalin pada build yang di-flash | pastikan `ld-musl` ada di ZIP |
| v6 | `userdata is mounted` | partisi `userdata` memang dipakai OrangeFox | — |
| v7 | `userdata is mounted` (masih) | `umount` tidak cukup / partisi tetap terpakai | — |
| v8 | build sukses | pindah target rootfs ke partisi **`system`** | data internal user tidak terhapus; boot belum diverifikasi |

Catatan v5: log sempat menunjukkan `chroot/bin/mkfs.ext4` ada tetapi tetap
"No such file or directory" — ini yang memunculkan hipotesis interpreter musl.

### 5.5 Daftar build Debian

| Build | Tag/asset | Ukuran | Hasil |
|---|---|---|---|
| Debian awal | `debian-whyred-202611291043` | ~416 MB | sukses build, gagal install (`/home` exists) |
| Debian | `debian-whyred-202611291119` | 416.177.556 B | perbaikan `/home`, apk dummy |
| Debian | `debian-whyred-202611291328` | 423.956.643 B | installer `dd`/log `/tmp` |
| Debian | `debian-whyred-202611291412` | 430.595.277 B | bawa toolset `chroot/` |
| v5 | `debian-whyred-v5` | — | penanda build + verifikasi ZIP |
| v6 | `debian-whyred-v6` | 430.604.857 B | salin loader musl |
| v7 | `debian-whyred-v7` | — | `umount` userdata sebelum `mkfs` |
| v8 | `debian-whyred-v8` | 430.614.697 B | rootfs ke partisi `system` |

URL v8:
`https://github.com/Dmr255/pmos-whyred/releases/download/debian-whyred-v8/debian-whyred-v8.zip`

Run GitHub Actions yang relevan (Debian): `46262449709`, `46263554130`, `46265050098`,
`46267058310`, `46270949606`, `46347798740` (v5), `46349910601` (v6),
`46353791360` (v7), `46355755142` (v8).

---

## 6. Detail teknis yang perlu diingat

### 6.1 Partisi

- pmOS installer memilih `system` dan membuat subpartisi di dalamnya
  (`/dev/mapper/mmcblk0p61p1` = boot, `p2` = root).
- Debian initramfs **tidak** memetakan subpartisi itu; karena itu skema dm dibuang.
- v8 menulis rootfs Debian langsung ke `by-name/system`:
  - `mkfs.ext4 -F -L debian_root /dev/block/bootdevice/by-name/system`
  - keuntungan: tidak menyentuh `userdata`/data internal, dan tidak bentrok dengan
    mount OrangeFox.
- Nomor partisi yang terlihat di log: `mmcblk0p61` (system/subpartisi pmOS),
  `mmcblk0p64` (data Android), `mmcblk0p63` (partisi lain), `mmcblk0p53` (persist).

### 6.2 Kernel & driver

- Kernel/DTB/firmware berasal dari pmOS (`7.2.15-sdm660`).
- GPU tetap llvmpipe; belum ada akselerasi Adreno di mainline untuk konfigurasi ini.
- Modul yang disalin dari pmOS harus cocok dengan kernel `boot.img` yang dipakai.

### 6.3 Lokasi log debug

- Installer recovery: **`/tmp/debian-install.log`** (di dalam recovery).
- Boot Debian: **`/tmp/boot-debug.log`** dan **`/tmp/dmesg.log`** di rootfs
  (mount partisi root dari recovery untuk membaca).
- Log recovery OrangeFox: biasanya `/tmp/recovery.log`, dan user sering menyalin ke
  `/sdcard/...` (mis. `Download/Telegram/`, `Audiobooks/`).

### 6.4 Keamanan

- Password image `user` / `147147` adalah **disengaja** dan publik untuk uji coba.
- Token GitHub (`ghp_...`) sempat tertulis di log lama. Semua kemunculan (48×) sudah
  diganti `<REDACTED_LEAKED_TOKEN>`; **token asli tetap harus di-revoke** di GitHub.

---

## 7. Status akhir

### Selesai
- Pipeline pmOS dan Debian berjalan di GitHub Actions.
- Rangkaian bug build Debian (permission, release repo, `/home`, `dd bs`, toolset,
  loader musl, unmount, partisi) sudah diperbaiki.
- `debian-whyred-v8.zip` berhasil di-build (430.614.697 byte).

### Belum / terblokir
- **Boot Debian v8 belum diverifikasi** di perangkat.
- **Font blank pmOS belum ditemukan akar masalahnya.**
- Token GitHub lama belum di-revoke.

### Risiko
- `system` mungkin terlalu kecil untuk rootfs + pertumbuhan; perlu dipantau.
- Tanpa akselerasi GPU, XFCE akan terasa lambat.
- Runner GitHub bisa flaky untuk job panjang (pernah ada run hilang ~90 menit).

---

## 8. Langkah selanjutnya (rekomendasi)

1. Flash `debian-whyred-v8.zip`, lalu periksa `/tmp/debian-install.log`
   (harus ada baris `BUILD 8`) dan `/tmp/boot-debug.log` (`root_mount=1`).
2. Jika boot gagal: baca `dmesg.log`, cek apakah kernel menemukan partisi `system`,
   lalu sesuaikan `fstab`/init.
3. Jika boot sukses tetapi font kosong juga di Debian: jalankan
   `fc-list`, `fc-match sans`, cek paket `fonts-dejavu-core`/`xfonts-base`,
   dan identifikasi aplikasi keyboard yang dipakai.
4. Revoke token GitHub lama dan pastikan tidak ada salinan lain di repo.
5. (Opsional) Kurangi ukuran image dan tambahkan mekanisme update tanpa flash ulang.

---

## 9. Lampiran — perintah penting

```sh
# pmOS: build via workflow
gh workflow run build.yml --repo Dmr255/pmos-whyred --ref main \
  -f dtb_variant=tianma -f marker=plasma-1

# Debian: build dengan nomor build
gh workflow run debian.yml --repo Dmr255/pmos-whyred --ref main -f build_no=8

# Pantau job
gh run view <RUN_ID> --repo Dmr255/pmos-whyred \
  --job=<JOB_ID> --log-failed

# Ambil link asset
gh api repos/Dmr255/pmos-whyred/releases/tags/debian-whyred-v8 \
  --jq '.assets[] | .name + " | " + (.size|tostring) + " | " + .browser_download_url'

# Cek isi ZIP tanpa ekstrak
unzip -l debian-whyred-v8.zip | grep -E 'BUILD.txt|chroot/bin/mkfs.ext4|boot.img|rootfs.tar.gz'
```

File kunci:
- `.github/workflows/build.yml` — pmOS/pmbootstrap
- `.github/workflows/debian.yml` — Debian (input `build_no`)
- `debian-build.sh` — debootstrap + mkboot + installer + release
- `boot.img` hasil `mkboot.py` — kernel pmOS + initramfs BusyBox custom
- `docs/session-log.md` — dokumen ini
