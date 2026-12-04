# Whyred Linux

Linux untuk **Xiaomi Redmi Note 5** (`xiaomi-whyred`, Snapdragon 636 / `sdm660`),
di-flash dari **OrangeFox recovery**.

Dokumentasi tersedia dalam dua bahasa / Documentation is available in two languages:

| Bahasa | Folder |
|--------|--------|
| English | [EN/](EN/Readme.md) |
| Indonesia | [ID/](ID/Readme.md) |

---

## Apa repo ini?

Repo ini adalah **pusat build + dokumentasi** untuk menjalankan Linux asli di
Redmi Note 5 (whyred). Isinya bukan ROM Android, melainkan:

1. **Pipeline CI/CD** (GitHub Actions) yang membangun image Linux siap-flash:
   - **Nura / postmarketOS** — Alpine + kernel pmOS `7.2.15-sdm660`, UI mobile
     Plasma Mobile (Wayland). Dibangun dengan `pmbootstrap`.
   - **Debian XFCE** — Debian bookworm arm64 + desktop XFCE4, memakai kernel,
     modul, dan firmware dari pmOS. Dibangun dengan `debootstrap`.
2. **Skrip build** (`debian-build.sh`) dan definisi workflow.
3. **Dokumentasi** teknis lengkap (arsitektur build, alur boot, riwayat bug)
   dalam bahasa Indonesia (`ID/`) dan Inggris (`EN/`), plus arsip sesi
   pengembangan (`docs/session-log.md`).

Semua hasil build dipublikasikan sebagai **GitHub Releases** berupa ZIP yang
bisa langsung di-flash dari recovery — tanpa perlu fastboot/PC.

---

## Cara pakai repo ini

### A. Sebagai pengguna — mau install Linux di whyred

1. Buka tab [**Releases**](https://github.com/Dmr255/pmos-whyred/releases).
2. Pilih image:
   - `pmos-whyred-*` → Nura/postmarketOS + Plasma Mobile.
   - `debian-whyred-v*` → Debian XFCE.
3. Unduh ZIP terbaru.
4. Boot HP ke **OrangeFox recovery**.
5. Flash ZIP-nya, lalu reboot.
6. Login: user `user`, password `147147` (sudo NOPASSWD).

> Installer Debian v8+ menulis rootfs ke partisi **`system`**, jadi data
> internal (`/data`) **tidak** terhapus. Tetap backup dulu untuk aman.

### B. Sebagai builder — mau bikin image sendiri

Repo ini memakai **GitHub Actions** dengan trigger manual
(`workflow_dispatch`). Tidak perlu build di HP.

1. Fork repo ini (atau pakai repo `Dmr255/pmos-whyred` jika punya akses).
2. Buka tab **Actions**.
3. Pilih workflow:
   - **Build Nura (pmOS) whyred** → isi `ui`, `channel`, `dtb_variant`,
     `marker`, lalu *Run workflow*.
   - **Build Debian XFCE whyred** → isi `build_no`, lalu *Run workflow*.
4. Tunggu job selesai (bisa ~20–60 menit).
5. Hasilnya otomatis dibuat sebagai **Release** baru; unduh ZIP dari sana.

Detail tiap langkah build ada di [EN/Project.md](EN/Project.md) atau
[ID/Project.md](ID/Project.md).

### C. Sebagai kontributor — mau ubah build

- Ubah `.github/workflows/build.yml` untuk image pmOS/Plasma Mobile.
- Ubah `.github/workflows/debian.yml` + `debian-build.sh` untuk image Debian.
- Commit & push ke `main`; workflow hanya jalan saat dipicu manual, jadi
  perubahan tidak otomatis mem-build sampai kamu menekan *Run workflow*.
- Update dokumentasi di `EN/` dan `ID/` bila mengubah perilaku build.

---

## Struktur

```
Whyred_linux/
├── Readme.md                        # indeks ini
├── EN/                              # English docs
│   ├── Readme.md
│   └── Project.md
├── ID/                              # Dokumentasi Indonesia
│   ├── Readme.md
│   └── Project.md
├── debian-build.sh                  # skrip build Debian XFCE
├── .github/workflows/
│   ├── build.yml                    # Nura/pmOS (Plasma Mobile)
│   └── debian.yml                   # Debian XFCE
└── docs/
    └── session-log.md               # arsip sesi (token di-redact)
```

---

## Ringkasan image

| Image | Basis | UI | Status |
|-------|-------|----|--------|
| **Nura / postmarketOS** | Alpine + kernel pmOS `7.2.15-sdm660` | Plasma Mobile (Wayland) | Boot, UI jalan; rendering font masih diselidiki |
| **Debian XFCE** | Debian bookworm arm64 + kernel pmOS | XFCE4 | Installer beres sampai v8, verifikasi boot berjalan |

Kredensial bawaan / Default credentials: `user` / `147147`.

---

## Keamanan

Token GitHub yang sempat terekspos saat pengembangan sudah di-redact dari arsip
log. **Rotasi token apa pun yang pernah muncul di log.** CI hanya memakai
`${{ secrets.GITHUB_TOKEN }}`.
