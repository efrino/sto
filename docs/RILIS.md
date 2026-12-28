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

Dari PC kantor, branch `main`, semua perubahan sudah di-commit:

```powershell
.\scripts\rilis.ps1 -Naik patch -Notes "- Login lebih stabil" -Optional
```

Urutannya: periksa akses GitHub dan SSH, naikkan versi, test, build, commit dan
push, tag + GitHub Release, unggah ke server 67, cek manifest. Tidak ada yang
dikirim sebelum test dan build lulus. Skrip meminta Anda mengetik tag-nya dulu.

| Opsi | Arti |
|---|---|
| `-Naik patch` / `minor` / `major` | naikkan versi otomatis |
| `-Version 1.2.0` | versi pasti; dipakai juga untuk mengulang rilis yang gagal |
| `-Optional` | boleh ditunda; tanpa ini update **wajib** dan handheld terkunci |
| `-DryRun` | tampilkan rencana saja |
| `-Ya` | lewati konfirmasi |

Bila unggah ke server gagal setelah GitHub Release jadi, ulangi dengan `-Version`
yang sama: skrip hanya mengunggah ulang. Bila SSH memperingatkan host key berubah,
cocokkan sidik jarinya dengan pengelola server sebelum menghapus kunci lama.

## Lewat tag manual (GitHub Actions)

Butuh secrets di bawah. Unggah ke server tetap dari PC kantor, karena GitHub tidak
bisa menjangkau server 67. Runner sendiri di PC kantor sengaja tidak dipakai:
repo ini publik, sehingga pull request orang luar bisa menjalankan kode di sana.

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

Nilainya ada di `android/key.properties` pada PC rilis. Jangan ditulis di repo
maupun chat. Kunci harus sama dengan APK yang sudah terpasang; kunci lain membuat
pembaruan ditolak dan ANDROID_ID (pemasangan NIK) berubah.

## Update otomatis

Aplikasi membaca `http://192.168.10.67/majsf_rest_api/upload/apk/sto/version.json`
saat dibuka, saat kembali ke depan, dan tiap 15 menit (bisa diganti saat build:
`--dart-define=APP_VERSION_URL=...`).

- build terpasang < `min_version_code`: **Update Wajib**, aplikasi terkunci.
- build terpasang < `version_code`: **Versi Baru Tersedia**, bisa "Nanti".
- manifest tidak terjangkau: aplikasi tetap jalan. Handheld di luar jaringan
  pabrik tidak ditawari update.

APK diunduh sebagai `.apkx` (APK yang di-XOR), karena inspeksi jaringan kantor
memotong unduhan APK apa adanya. Aplikasi membaliknya lalu mencocokkan ukuran dan
sha256. Admin bisa memicu lewat Setting > Cek pembaruan.

GitHub tidak bisa menjangkau server itu, jadi unggah dari PC kantor (butuh SSH):

```powershell
.\scripts\publish-release.ps1 -Tag v1.2.1             # update wajib
.\scripts\publish-release.ps1 -Tag v1.2.1 -Optional   # boleh ditunda
.\scripts\publish-release.ps1 -Tag v1.2.1 -Lokal      # dari build/release, bukan GitHub
```

Update wajib mengunci semua handheld yang terhubung dalam 15 menit. Saat event STO
berjalan, pakai `-Optional` atau tunggu selesai.

Versi sebelum 1.2.0 belum punya fitur ini: pasang 1.2.0 manual sekali.
