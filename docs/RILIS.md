# Versi & rilis STO

Aturannya sama dengan MIMS dan GR Scanner: rilis hanya terjadi lewat **tag**
`vX.Y.Z`, bukan setiap push ke `main`.

| Perubahan | Naikkan | Contoh |
|---|---|---|
| Perbaikan bug | PATCH | `v1.2.0` -> `v1.2.1` |
| Fitur baru | MINOR | `v1.2.1` -> `v1.3.0` |
| Perubahan besar / tidak kompatibel | MAJOR | `v1.3.0` -> `v2.0.0` |

- `versionName` = tag tanpa `v`.
- `versionCode` = `MAJOR*10000 + MINOR*100 + PATCH` (v1.2.0 = 10200). MINOR dan
  PATCH maksimal 99.
- Versi terpasang tampil di layar login dan di bagian bawah Setting.

## Kenapa pubspec.yaml ikut diubah

Berbeda dengan MIMS, `version:` di `pubspec.yaml` **wajib** sama dengan tag;
workflow menolak tag yang tidak cocok. Build debug aplikasi ini memakai kunci
release, jadi bisa dipasang di atas APK rilis. Kalau build di pubspec lebih
rendah, Android menolaknya sebagai penurunan versi, dan memasang lewat uninstall
menghapus antrean kiriman yang belum sampai server.

## Tiap rilis: satu perintah

Dari branch `main`, semua perubahan sudah di-commit:

```powershell
.\scripts\rilis.ps1 -Naik patch -Notes "- Login lebih stabil" -Optional
```

Skrip menaikkan versi, menjalankan test, commit, push, lalu push tag. Sisanya
dikerjakan GitHub Actions, tanpa SSH:

1. Test, build APK bertanda tangan, GitHub Release.
2. Actions memanggil `POST https://mspin.newarmada.biz/sto-v2/api/app/release-hook`.
3. Server sto-v2 mengunduh APK dari GitHub, mencocokkan ukuran, sha256, nama paket
   dan versinya, lalu menaruhnya di folder `public/apk/sto`.
4. Handheld ditawari update.

| Opsi | Arti |
|---|---|
| `-Naik patch` / `minor` / `major` | naikkan versi otomatis |
| `-Version 1.2.0` | versi pasti |
| `-Optional` | boleh ditunda; tanpa ini update **wajib** dan handheld terkunci |
| `-DryRun` | tampilkan rencana saja |
| `-Ya` | lewati konfirmasi |

GitHub Release sudah jadi tetapi pendaftaran ke server gagal? Daftarkan ulang saja:

```powershell
gh workflow run release.yml -R efrino/sto --ref v1.2.1
```

## Lewat tag manual

Baris pertama `[opsional]` pada pesan tag membuat update boleh ditunda.

```powershell
.\scripts\release.ps1 -SetVersion 1.2.1
git commit -am "chore: rilis 1.2.1"
git push origin main
git tag -a v1.2.1 -m "- Login lebih stabil"
git push origin v1.2.1
```

GitHub Actions (`.github/workflows/release.yml`) menjalankan test, membangun APK
bertanda tangan, lalu membuat GitHub Release berisi `sto-1.2.1-10201.apk`, `.apkx`,
dan `version.json`. Pesan tag tampil di dialog update; tulis dalam bahasa operator.

Tag yang sudah dipakai tidak boleh dipakai ulang. Rollback = rilis ulang kode
lama dengan versi lebih tinggi, karena Android tidak bisa turun versi.

## Cadangan dari PC

```powershell
.\scripts\release.ps1 -Notes "- Login lebih stabil"   # test, build, GitHub Release
.\scripts\release.ps1 -BuildOnly -Notes "- Login lebih stabil"   # hasil di build/release/
```

## Secrets GitHub Actions

| Secret | Isi |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | berkas `.jks` dalam base64 |
| `ANDROID_KEYSTORE_PASSWORD` | `storePassword` |
| `ANDROID_KEY_PASSWORD` | `keyPassword`; boleh kosong bila sama dengan `storePassword` |
| `ANDROID_KEY_ALIAS` | `keyAlias` |
| `GOOGLE_SERVICES_JSON` | isi `android/app/google-services.json` |
| `RELEASE_HOOK_TOKEN` | sama dengan `RELEASE_HOOK_TOKEN` di `.env` sto-v2 |

Nilainya ada di `android/key.properties` pada PC rilis. Jangan ditulis di repo
maupun chat. Kunci harus sama dengan APK yang sudah terpasang; kunci lain membuat
pembaruan ditolak dan ANDROID_ID (pemasangan NIK) berubah.

## Server sto-v2 (sekali saja)

1. Pasang `AppRelease.php`, `ApkInfo.php`, dan rute `api/app/release-hook`.
2. Buat folder `public/apk/sto` yang bisa ditulisi user web server.
3. Isi `RELEASE_HOOK_TOKEN` di `.env` dengan teks acak panjang, sama dengan secret
   GitHub. Kosong berarti hook mati.
4. PHP perlu ekstensi `curl` dan `zip`, dan server harus bisa membuka `github.com`.
5. Hook sebaiknya menolak tag yang lebih tua dari `version_code` yang sedang dipakai.
   Workflow sudah memeriksanya, tetapi panggilan manual ke hook tidak.

## Mengelola rilis dari MIMS

Menu **Admin > STO > Rilis Aplikasi** (backend `api/app/cms` di sto-v2 mspin):

- melihat versi production dan versi yang terpasang di tiap handheld (30 hari);
- mengunggah APK release tanpa GitHub. APK diperiksa: package, tanda tangan
  keystore rilis, dan build harus lebih besar dari versi terakhir;
- mengubah versi tertua yang boleh dipakai, menonaktifkan versi bermasalah;
- membagikan `https://mspin.newarmada.biz/sto-v2/app/download` lewat QR/WhatsApp;
- mengirim pengumuman ke menu Pesan semua operator, sekaligus push notification.

Rilis lewat tag GitHub otomatis masuk ke daftar yang sama. APK yang diunggah dari
MIMS tidak dibuatkan GitHub Release dan tag, jadi naikkan juga versi di
`pubspec.yaml` supaya rilis berikutnya tidak memakai nomor yang sama.

Server perlu `docs/sql/2026-12-28_rilis_aplikasi.sql` (repo sto-v2) dijalankan di
`majsf_sto`, dan `FONNTE_TOKEN` di `.env` bila WhatsApp otomatis dipakai.

Handheld melaporkan versinya tiap cek update, mulai rilis setelah 1.2.1.

## Push notification

Notifikasi dikelola di MIMS, Admin > STO > Notifikasi Aplikasi: menu tujuan,
target, jadwal, dan notifikasi rutin. sto-v2 mengirimnya lewat Firebase Cloud
Messaging ke topik `sto-app` (semua handheld) atau `sto-user-<NIK>` (handheld
tempat NIK itu sedang login). Isinya juga ada di menu Notifikasi aplikasi.

Menu tujuan ditentukan `lib/core/navigation/menu_tujuan.dart` dan harus sama
dengan `AppNotifAdmin::TUJUAN` di sto-v2.

1. Firebase Console: tambah aplikasi Android `com.maj.sto_prep`, unduh
   `google-services.json` ke `android/app/` (tidak masuk git), dan isi secret
   `GOOGLE_SERVICES_JSON` dengan isi berkasnya.
2. Server sto-v2: taruh kunci service account dari project yang **sama** di
   `writable/firebase-service-account.json`. Berkas ini rahasia. Langkah
   lengkapnya, termasuk tabel dan cron, ada di `docs/notifikasi.md` repo sto-v2.

Handheld perlu Google Play Services dan internet ke Google. Tanpa itu notifikasi
tetap terbaca di menu Notifikasi. Build tanpa `google-services.json` tetap jalan,
hanya push-nya mati.

## Update otomatis

Aplikasi membaca `https://mspin.newarmada.biz/sto-v2/apk/sto/version.json`
saat dibuka, saat kembali ke depan, dan tiap 15 menit (bisa diganti saat build:
`--dart-define=APP_VERSION_URL=...`).

- build terpasang < `min_version_code`: **Update Wajib**, aplikasi terkunci.
- build terpasang < `version_code`: **Versi Baru Tersedia**, bisa "Nanti".
- manifest tidak terjangkau: aplikasi tetap jalan.

APK diunduh sebagai `.apkx` (APK yang di-XOR), karena inspeksi jaringan kantor
memotong unduhan APK apa adanya. Aplikasi membaliknya lalu mencocokkan ukuran dan
sha256. Admin bisa memicu lewat Setting > Cek pembaruan.

Update wajib mengunci semua handheld yang terhubung dalam 15 menit. Saat event STO
berjalan, pakai `-Optional` atau tunggu selesai.

Versi sebelum 1.2.0 belum punya fitur ini: pasang manual sekali. Begitu juga APK uji
1.2.0 tanggal 28 Desember 2026, karena masih membaca alamat server 67.
