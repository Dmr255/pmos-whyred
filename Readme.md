# Whyred Linux — headless CLI

Linux **terminal-only** untuk **Xiaomi Redmi Note 5 / 5 Pro** (`xiaomi-whyred`,
Snapdragon 636 / `sdm660`), di-flash dari **OrangeFox recovery**.
Tanpa GUI, tanpa compositor, tanpa lockout: `tty1` langsung tampil di layar
dengan font kernel TER16x32.

Dokumentasi: [EN/](EN/Readme.md) · [ID/](ID/Readme.md) ·
[audit & patch](docs/HEADLESS-AUDIT.md) · [arsip sesi](docs/session-log.md).

---

## Apa repo ini?

Ini **bukan** ROM Android dan **bukan** pmaports. Repo ini hanya berisi
pipeline build + dokumentasi. Definisi device ada di
`gitlab.nura.eco/nura/pmaports` dan di-patch **di runner GitHub Actions** oleh
`scripts/patch-pmaports.sh` — tidak ada kernel source yang di-clone/disimpan
lokal.

Dua image yang dihasilkan, keduanya headless:

| Image | Basis | Tampilan |
|---|---|---|
| **Nura / postmarketOS** | Alpine + kernel pmOS `7.2.15-sdm660` (`ui=none`) | Framebuffer console `tty1` + TER16x32 |
| **Nura / postmarketOS + SXMO** | Alpine + kernel pmOS, `ui=sxmo-de-sway` (Sway, UI paling ringan) | SXMO + fallback console `tty1` TER16x32 |
| **Debian headless** | Debian bookworm arm64 + kernel pmOS | Framebuffer console `tty1` + agetty | **Tidak didukung** — masih kernel panic, workflow dimatikan |

Keduanya: Wi-Fi `wlan0` (WCNSS/ath10k), USB host + dual-role OTG, SSH sebagai
escape hatch, login `user` / `147147`.

---

## Build (cloud only)

- `git push` ke `main` → otomatis jalankan
  **Build headless CLI pmOS whyred** (artifact: `boot.img`, `rootfs.img`, `.apk`)
  dan **Build headless Debian CLI whyred** (artifact: ZIP recovery).
- `workflow_dispatch` → build manual (zip OrangeFox untuk pmOS via
  `build.yml`, Debian via `debian.yml`).
- Semua runner melakukan `rm -rf /usr/share/dotnet /usr/local/lib/android
  /opt/ghc` sebelum `pmbootstrap` agar kernel build tidak kehabisan disk.
- **Dilarang** build lokal: tidak ada `pmbootstrap build/install` di perangkat,
  tidak ada kernel tree lokal.

---

## Struktur

```
├── Readme.md
├── EN/, ID/                         # dokumentasi
├── debian-build.sh                  # debootstrap headless + repack boot.img
├── device-xiaomi-whyred/            # deviceinfo.snippet (cmdline, DTB, zram)
├── linux-postmarketos-qcom-sdm660/  # config.snippet (fbcon, Wi-Fi, USB)
├── rootfs/                          # init scripts + systemd/OpenRC units
├── scripts/
│   ├── patch-pmaports.sh            # patch config/APKBUILD di runner
│   └── install-rootfs-config.sh     # inject service ke rootfs
├── .github/workflows/
│   ├── build-pmos-whyred.yml        # CLI headless, upload-artifact@v4 (manual)
│   ├── build-pmos-whyred-sxmo.yml   # SXMO ringan, upload-artifact@v4 (manual)
│   ├── build.yml                    # recovery zip headless (manual)
│   └── debian.yml                   # Debian headless (push + dispatch)
└── docs/
    ├── HEADLESS-AUDIT.md            # audit, root cause, checklist
    └── session-log.md               # arsip sesi lama (token di-redact)
```

---

## Verifikasi cepat setelah flash

```sh
cat /sys/class/graphics/fb0/blank
ps aux | grep '[a]getty'
ip link show wlan0 && iw dev
lsusb
dmesg | grep -iE 'fbcon|wcnss|ath10k|dwc3'
rc-status -a 2>/dev/null || systemctl status headless-console wifi-headless usb-otg
```

Detail lengkap ada di [docs/HEADLESS-AUDIT.md](docs/HEADLESS-AUDIT.md).

---

## Keamanan

Token GitHub yang pernah terekspos di arsip log sudah di-redact. **Rotasi
token apa pun yang pernah muncul di log.** CI hanya memakai
`${{ secrets.GITHUB_TOKEN }}`.
