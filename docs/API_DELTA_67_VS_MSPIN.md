# Endpoint & perubahan API di server 67 yang belum ada di mspin (sto-v2)

Tanggal: 12 September 2026, diperbarui **14 September**. Dibandingkan langsung
ke kedua server dengan permintaan sungguhan — bukan dari ingatan.

> **Keadaan 14 Sep:** mspin **sudah** memasang §1–§3 (PIN admin + token,
> `pin-set`, `token_diperlukan` pada endpoint admin) — terima kasih. Yang
> masih tertinggal: §4 (penjaga pemilik scan), §5 (`created_by_nik`), §6
> (PIN wajib + PIN awal), dan **satu perbaikan pada §2** di bawah (token
> diperpanjang, bukan diganti, saat penyegaran). Yang **sudah sama** di keduanya
dan karena itu tidak dibahas di sini: `device-claim`, `device-claims`, seluruh
`chat-*` (termasuk `dibaca_sampai`), `allow_print`/`total_tim` pada event,
seluruh `tag-ok-*`, dan penolakan `allow_print` pada `print-tag`.

Skrip tambalan idempoten untuk tiap butir disertakan di
`docs/tambalan_sto_v2/` (salinan dari `/root/` server 67): `patch_pin_admin.py`,
`patch_scan_pemilik.py`, `patch_nik_pencetak.py`. Ketiganya menulis ke jalur
CI3 server 67 (`application/controllers/api/Sto.php`, `application/models/
sto/…`) — untuk sto-v2 (CI4) penanda teksnya perlu disesuaikan, tapi logika
dan bentuk balasannya persis seperti yang didokumentasikan di sini.

Konvensi yang berlaku di semua contoh: body `application/json`; angka dikirim
sebagai angka; string kosong `""` bukan `null`; waktu `"YYYY-MM-DD HH:MM:SS"`
zona Asia/Jakarta.

---

## 1. `POST /sto/pin-set` — BARU

Menyetel atau mengganti PIN akun **admin**. Setelah PIN ada, `login` akun itu
wajib membawa PIN, dan setiap endpoint admin wajib membawa token sesi
(lihat §2 dan §3). Operator tidak punya PIN dan tidak bisa memanggil ini.

### Payload

| Field | Tipe | Wajib | Keterangan |
|---|---|---|---|
| `nik` | string | ya | NIK akun admin yang PIN-nya disetel |
| `pin_baru` | string | ya | 4–8 digit angka (`^[0-9]{4,8}$`) |
| `pin_lama` | string | bila sudah ber-PIN | PIN yang berlaku sekarang. Boleh diganti dengan token sesi yang masih hidup (header `Authorization: Bearer …`). |

```json
{"nik": "F.9964", "pin_baru": "246810", "pin_lama": "135791"}
```

### Response 200

| Field | Tipe | Keterangan |
|---|---|---|
| `status` | string | `"success"` |
| `message` | string | |
| `token` | string | Token sesi **baru**, 48 karakter heksadesimal. Token lama dicabut pada saat yang sama — pemanggil wajib menyimpan yang baru. |

```json
{"status": "success", "message": "PIN tersimpan. Mulai sekarang login akun ini memerlukan PIN.", "token": "f613c56bd5f7…"}
```

### Response gagal

| HTTP | `message` | Sebab |
|---|---|---|
| 400 | `PIN harus 4-8 digit angka.` | `pin_baru` tidak sesuai pola |
| 401 | `PIN lama salah atau sesi tidak sah.` | akun sudah ber-PIN, tapi `pin_lama` salah dan token tidak sah |
| 403 | `PIN hanya untuk akun admin.` | NIK bukan admin |
| 404 | `NIK "…" tidak terdaftar` | |

### Penyimpanan

Kolom baru `users.pin_hash VARCHAR(255) NULL` (bcrypt, `password_hash`),
`users.token VARCHAR(64) NULL`, `users.token_expires_at DATETIME NULL`.

---

## 2. `POST /sto/login` — DIUBAH (field baru, tanggapan baru)

Kontrak lama tetap berlaku utuh untuk operator. Yang baru hanya menyangkut
akun admin.

### Payload — field baru

| Field | Tipe | Wajib | Keterangan |
|---|---|---|---|
| `pin` | string | admin ber-PIN | PIN akun. Diabaikan untuk akun yang belum ber-PIN dan untuk operator. |
| *(header)* `Authorization` | string | — | `Bearer <token>`. Pengganti `pin` untuk **penyegaran sesi**: token yang masih hidup diterima dan **masa berlakunya diperpanjang — tokennya SAMA, tidak diganti**. Aplikasi memakai ini tiap 15 detik supaya PIN tidak diketik berulang. |

> **Perbaikan 14 Sep (mspin masih memakai versi lama):** pada penyegaran,
> server 67 kini **memperpanjang** token yang sama, bukan menerbitkan yang
> baru. Versi yang mspin pasang menerbitkan token baru tiap penyegaran —
> akibatnya dua penyegaran yang kebetulan bersamaan (denyut 15 detik +
> kembali ke beranda) membuat yang kedua membawa token yang baru saja
> dicabut, dan admin terlempar tanpa sebab. Token baru hanya lahir dari login
> dengan **PIN**; itulah yang mencabut sesi di perangkat lain. Perubahannya
> satu blok di `login` (cabang `token_sah`): panggil `set_token(id, token_lama,
> kedaluwarsa_baru)` lalu kembalikan `token_lama`.

```json
{"nik": "F.9964", "android_id": "448763652278", "pin": "246810"}
```

### Response 200 — field baru

| Field | Tipe | Keterangan |
|---|---|---|
| `pin_belum_diatur` | int `0`/`1` | `1` bila akun ini admin yang **belum** menyetel PIN. Aplikasi memakainya untuk mengingatkan. Selalu `0` untuk operator. |
| `data.token` | string | Hanya ada bila login admin lewat PIN atau token yang sah. 48 hex, berlaku 12 jam sejak diterbitkan; tiap login/penyegaran yang berhasil menerbitkan yang baru dan mencabut yang lama. |

```json
{
  "status": "success",
  "message": "Login berhasil",
  "pin_belum_diatur": 0,
  "device_dicek": false,
  "data": {
    "id": 2, "nik": "F.9964", "role": "admin", "permissions": ["prepare","scan","cancel"],
    "tim": "", "device_id": 57, "device_name": "022-MPC-TBN", "android_id": "448763652278",
    "token": "f613c56bd5f7…",
    "created_by": null, "created_at": "2026-09-03 08:39:11", "updated_at": "", "area": [], "total_area": 0
  }
}
```

### Response gagal — baru

| HTTP | Body | Sebab |
|---|---|---|
| 401 | `{"status":"failed","message":"Akun admin ini dilindungi PIN. Masukkan PIN.","pin_diperlukan":1}` | admin ber-PIN, tapi `pin` tidak dikirim dan tidak ada token yang sah |
| 401 | `{"status":"failed","message":"PIN salah."}` | `pin` dikirim tapi salah |

| 401 | `{"status":"failed","message":"Akun admin ini belum punya PIN. Minta admin lain menyetelkan PIN awal lewat Setting > User & Izin, lalu login dengan PIN itu.","pin_belum_diatur":1}` | akun admin **tanpa PIN** — tidak bisa login sama sekali (lihat §6) |

`pin_diperlukan` (int `1`) adalah isyarat bagi klien untuk **menampilkan kolom
PIN** — bukan pesan gagal. Klien mengulang `login` dengan `pin`.

Field tambahan pada response 200 (14 Sep): `pin_harus_ganti` (int `0`/`1`) —
`1` bila PIN yang dipakai masuk adalah **pemberian admin lain** dan belum
diganti pemiliknya. Klien wajib mengantar ke layar ganti PIN sebelum apa pun;
`pin-set` dengan token sesi (tanpa `pin_lama`) menyelesaikannya.

Urutan pemeriksaan di server: NIK dikenali → (operator) perangkat → (admin)
PIN/token → sukses. Jadi 404 NIK tetap lebih dulu daripada 401 PIN.

---

## 3. Semua endpoint admin — DIUBAH (wajib token bagi admin ber-PIN)

Berlaku untuk setiap endpoint yang dipagari `is_admin()`: `user-list`,
`user-update`, `user-delete`, `device-list`, `device-detail`, `device-create`,
`device-update`, `device-delete`, `device-claims`, `event-create`,
`event-update`, `event-delete`, `cancel-requests`, `cancel-approve`,
`cancel-reject`, `chat-mute`, `printer-setting` (POST), dan `register`
(gerbang `created_by`).

### Cara membawa token

| Cara | Bentuk | Catatan |
|---|---|---|
| Header (disarankan) | `Authorization: Bearer <token>` | Dipakai aplikasi |
| Parameter | `token=<token>` di query (GET) atau body (POST) | Untuk klien yang tidak bisa mengatur header |

### Aturan

- Admin **yang sudah ber-PIN**: wajib membawa token yang sah dan belum
  kedaluwarsa. Tanpa itu → 401 di bawah.
- Admin **yang belum ber-PIN**: **ditolak 401** `pin_belum_diatur:1` (sejak
  14 Sep; masa peralihan dihapus — lihat §6).
- Operator: tidak berubah (mereka memang tidak boleh ke endpoint ini → 403
  seperti sebelumnya).

### Response gagal — baru

| HTTP | Body |
|---|---|
| 401 | `{"status":"failed","message":"Sesi admin tidak sah atau sudah berakhir. Login ulang dengan PIN.","token_diperlukan":1}` |

`token_diperlukan` (int `1`) berarti klien harus `login` ulang dengan PIN
untuk mendapat token baru.

> **Perhatian untuk web admin:** begitu tambalan ini masuk ke sto-v2 dan
> seorang admin menyetel PIN, panggilan web admin atas nama NIK itu
> (`cancel-approve`, `event-update`, …) **ditolak 401** sampai web-nya ikut
> mengirim token dari `login`.

---

## 4. `POST /sto/scan-tag` — DIUBAH (penjaga pemilik angka)

Payload tidak berubah. Yang baru: **hasil hitung satu tim hanya boleh diubah
NIK yang mencatatnya.** Tim lain tetap bebas mengisi slotnya sendiri.

Diperiksa **sebelum** mekanisme `confirm` — jadi `confirm: true` tidak bisa
dipakai merebut angka rekan setim.

### Response 403 — baru

| Field | Tipe | Keterangan |
|---|---|---|
| `status` | string | `"failed"` |
| `message` | string | Kalimat siap tampil, menyebut siapa, berapa, kapan |
| `tim` | string `"A"`/`"B"` | Tim yang slotnya terkunci |
| `qty_lama` | int | Angka yang sudah tersimpan |
| `nik_lama` | string | Pencatatnya — satu-satunya yang boleh mengubah |
| `scanned_at` | string datetime | Waktu pencatatan |
| `data` | object | Baris tag lengkap (bentuk `format_tag`, sama dengan `tag-detail`) |

```json
{
  "status": "failed",
  "message": "Tag ini sudah discan tim B oleh A.10359 (5 pcs, 2026-09-07 09:57:07). Hanya A.10359 yang boleh mengubah angkanya.",
  "tim": "B", "qty_lama": 5, "nik_lama": "A.10359", "scanned_at": "2026-09-07 09:57:07",
  "data": { "...": "..." }
}
```

Urutan pemeriksaan: tag ada → tag tidak dibatalkan → **pemilik slot** →
`confirm` → simpan. Tag yang dibatalkan tetap dijawab
`"Tag ini sudah dibatalkan, tidak bisa discan"` lebih dulu (tidak berubah).

Penting: sto-v2 saat ini **tidak** punya penjaga ini — terbukti 8 Sep 2026 uji
tulis lewat sto-v2 menimpa hitungan produksi.

---

## 5. Field `created_by_nik` pada semua response tag — DIUBAH

`format_tag()` — bentuk `data` yang dipakai `tag-detail`, `print-tag`,
`scan-tag`, `cancel-request`, `cancel-approve`, `cancel-reject`, `cancel-tag`,
dan tiap baris `tag-list` — mendapat satu field baru:

| Field | Tipe | Keterangan |
|---|---|---|
| `created_by_nik` | string | NIK pencetak tag. `""` bila pencetaknya sudah dihapus. Melengkapi `created_by` (int, `users.id`) yang tidak berarti apa-apa di layar operator. |

```json
{"id_tag": "STO260907-28307", "created_by": 57, "created_by_nik": "A.10359", "...": "..."}
```

Implementasi: `LEFT JOIN users ucre ON s.created_by = ucre.id` di
`M_sto_scan::select_tag_lengkap()`. Di sto-v2 `tag-list` mungkin sudah
mengirimnya lewat jalur tersendiri; `tag-detail` belum (diperiksa 12 Sep).

---

## 6. PIN awal dari admin lain — `register` & `user-update` DIUBAH (14 Sep)

Menutup celah "siapa yang login duluan yang menyetel PIN-nya": **tidak boleh
ada akun admin tanpa PIN**, dan PIN pertama **selalu diberikan admin lain**
yang sudah dipercaya, lalu wajib diganti pemiliknya pada login pertama.

### `POST /sto/register` — field baru

| Field | Tipe | Wajib | Keterangan |
|---|---|---|---|
| `pin` | string | **ya bila `role` = `admin`** | 4–8 digit. PIN awal, dipilih admin yang mendaftarkan. Diabaikan untuk operator. |

Tanpa `pin` pada `role: admin` → **400** `Akun admin wajib diberi PIN awal 4-8 digit (field "pin").`
Akun yang lahir dari sini punya `ber_pin: 1`, `pin_harus_ganti: 1`.

### `POST /sto/user-update` — field baru

| Field | Tipe | Keterangan |
|---|---|---|
| `pin_baru` | string | 4–8 digit. Mengatur (ulang) PIN akun **admin** sasaran: untuk akun lama yang belum ber-PIN, atau admin yang lupa PIN. Token sesi sasaran **dicabut**; `pin_harus_ganti` disetel `1`. Pada sasaran operator → 400 `pin_baru hanya untuk akun admin`. |

### `format_user` — field baru (muncul di `login`, `register`, `user-list`, `user-update`)

| Field | Tipe | Keterangan |
|---|---|---|
| `ber_pin` | int `0`/`1` | akun sudah punya PIN. Selalu `0` untuk operator. Hash-nya sendiri tidak pernah dikirim. |
| `pin_harus_ganti` | int `0`/`1` | PIN-nya pemberian admin lain, belum diganti pemiliknya |

### Penyimpanan

Kolom baru `users.pin_harus_ganti TINYINT(1) NOT NULL DEFAULT 0`.

### Alur yang dimaksud

1. Admin A (sudah ber-PIN, bertoken) membuat/menyunting akun admin B dengan
   PIN awal, menyampaikannya **langsung** ke B.
2. B login dengan PIN awal → 200 + `pin_harus_ganti: 1` + token.
3. Aplikasi memaksa B ke layar ganti PIN; B memanggil `pin-set` dengan token
   (tanpa `pin_lama`) → token baru, `pin_harus_ganti: 0`.
4. Sejak itu hanya B yang tahu PIN-nya. A tidak bisa masuk sebagai B.

Orang yang tahu NIK B tapi bukan PIN awalnya tidak pernah bisa masuk — tidak
ada lagi jendela "login dulu, setel PIN belakangan".

---

## 7. Satu NIK, satu perangkat — realtime (tidak butuh endpoint baru)

Diperiksa 14 Sep: keduanya sudah terpenuhi oleh kontrak yang ada, asalkan
§2 (versi diperbaiki) berlaku.

| Peran | Mekanisme | Waktu terdeteksi |
|---|---|---|
| Operator | `users.device_id` + `login` menolak 403 `"Anda tidak terdaftar di perangkat ini"` untuk `android_id` lain. Pindah perangkat = `device-claim` (memindahkan pemasangan, mencabut yang lama). Aplikasi menanyai `login` tiap 15 detik dan keluar setelah **dua** penolakan beruntun. | ≤ 30 detik |
| Admin | **Satu token sesi per akun.** Login dengan PIN di perangkat B menerbitkan token baru dan mencabut milik A. Penyegaran A berikutnya (Bearer token lama) → 401 `pin_diperlukan` → keluar setelah dua penolakan. Admin tidak diikat ke `android_id` (ia perlu bisa menangani masalah dari handheld mana pun), tapi hanya **satu** sesi yang hidup pada satu waktu. | ≤ 30 detik |

Dua penolakan beruntun (bukan satu) disengaja: satu 401/403 telanjang dari
perantara jaringan (proxy, CDN, captive portal) tidak boleh mengeluarkan
orang — dan hanya penolakan **berAMPLOP JSON** dari API STO yang dihitung.

Yang belum tertutup di mspin: admin **tanpa PIN** (`pin_belum_diatur`) tidak
punya token, jadi belum terikat satu sesi. §6 menutupnya (login tanpa PIN
ditolak sama sekali).

---

## 8. Mode 1 tim / 2 tim di aplikasi (tidak butuh endpoint baru)

`events.total_tim` sudah ada di mspin. Yang berubah 14 Sep ada di aplikasi:
hitungan yang sudah tersimpan dibaca dari `nik_a/qty_a/updated_a` dan
`nik_b/qty_b/updated_b` pada `tag-detail` (bukan dari catatan perangkat), dan
pada event `total_tim = 1` layar scan tidak lagi membedakan tim — satu
hitungan per tag, operator tanpa tim pun boleh menghitung (`tim` tetap
dikirim `"A"`, sesuai dokumentasi: "aplikasi tetap mengirim tim seperti
biasa; server yang memutuskan cara menulisnya").

---

## 9. `token-check` & `logout` — SUDAH ADA di mspin (14 Sep), disamakan ke 67

Dua endpoint baru dari tim mspin (dokumentasi "63 rute"). Server 67 kini
membalas identik (blok 21). Aplikasi memakainya sejak 14 Sep.

### `GET|POST /sto/token-check?nik=` + `Authorization: Bearer …`

Memeriksa token sesi admin **tanpa menyentuhnya** — tidak diperpanjang, tidak
diganti. Inilah denyut 15 detik yang dipakai aplikasi untuk admin (menggantikan
`login`), sehingga balapan rotasi token (§2b) tidak lagi bisa terjadi apa pun
versi `login`-nya.

| HTTP | Body | Arti |
|---|---|---|
| 200 | `{"status":"success","message":"Token valid","token_valid":1,"pin_diperlukan":0,"expires_at":"2026-09-14 22:43:31"}` | sesi hidup |
| 200 | `{"status":"success","token_valid":0,"pin_diperlukan":0,"pin_belum_diatur":1}` | admin belum ber-PIN (masa peralihan mspin) |
| 401 | `{"status":"failed","message":"Sesi admin tidak sah atau sudah berakhir. Masukkan PIN.","token_valid":0,"pin_diperlukan":1,"alasan":"token_kosong"|"token_tidak_cocok"|"token_kedaluwarsa"}` | aplikasi keluar setelah dua kali beruntun |
| 403 | `{"status":"failed","message":"Token hanya untuk akun admin."}` | operator |

### `POST /sto/logout` — body `{"nik":"…"}` + `Authorization: Bearer …`

Mencabut token di server. Hanya token yang **sah** yang bisa mencabut — orang
lain tidak bisa mengeluarkan admin hanya dengan tahu NIK-nya.

| HTTP | Body |
|---|---|
| 200 | `{"status":"success","message":"Sesi dicabut. Login berikutnya memerlukan PIN."}` |
| 400 | `errors: ["token wajib dikirim (Authorization: Bearer ...)"]` |
| 401 | `{"status":"failed","message":"Token tidak sah atau sudah berakhir.","token_valid":0}` |

Aplikasi memanggilnya saat admin menekan Keluar; kegagalannya didiamkan
(sesi lokal tetap dihapus).

---

## 10. `GET /sto/device-lookup` — BARU (14 Sep), belum ada di mspin

Menjawab satu pertanyaan sebelum siapa pun login: *perangkat dengan
ANDROID_ID ini sudah terdaftar dengan nama apa?* Dipakai aplikasi di layar
pembuka setelah pasang ulang — bila dikenal, layar penamaan dilewati dan
langsung ke login.

**Tanpa `nik`, sengaja publik dan sengaja miskin**: hanya nama + id, tidak
ada daftar, tidak ada NIK yang terpasang, tidak ada pencarian sebagian. Nama
perangkat bukan rahasia (stikernya tertempel di alatnya). Versi lama fitur
ini memanggil `device-detail` (khusus admin) dengan NIK admin yang ditanam
di APK — lubang yang sudah ditutup; endpoint ini penggantinya.

### Payload

| Field | Di | Tipe | Wajib |
|---|---|---|---|
| `android_id` | query | string ≤ 64 | ya |

### Response

| HTTP | Body |
|---|---|
| 200 | `{"status":"success","message":"Perangkat dikenal","terdaftar":1,"data":{"id":66,"name":"R-8066"}}` |
| 404 | `{"status":"failed","message":"Perangkat belum terdaftar","terdaftar":0}` |
| 400 | `{"status":"failed","message":"Parameter \"android_id\" wajib diisi."}` |

`data.id` int (`devices.id`), `data.name` string, `terdaftar` int 0/1.

Aplikasi memperlakukan 404 berAMPLOP, jaringan mati, **dan HTML 404 dari
deployment yang belum punya endpoint ini** sama saja: layar penamaan
ditampilkan seperti biasa. Jadi aman dipasang di mspin kapan saja.

---

## Ringkasan untuk dev sto-v2

| # | Perubahan | Jenis | Skrip |
|---|---|---|---|
| 1 | `POST pin-set` | endpoint baru | `patch_pin_admin.py` |
| 2 | `login`: `pin`, `pin_belum_diatur`, `data.token`, 401 `pin_diperlukan` | field + tanggapan baru | `patch_pin_admin.py` |
| 3 | `is_admin()`: token wajib bagi admin ber-PIN, 401 `token_diperlukan` | perilaku baru, semua endpoint admin | `patch_pin_admin.py` |
| 4 | `scan-tag`: 403 penjaga pemilik | tanggapan baru | `patch_scan_pemilik.py` |
| 5 | `created_by_nik` di `format_tag` | field baru | `patch_nik_pencetak.py` |
| 6 | `register` `pin` wajib utk admin; `user-update` `pin_baru`; `ber_pin`/`pin_harus_ganti`; login tanpa PIN ditolak | field + perilaku baru | `patch_pin_wajib.py` |
| 2b | `login` penyegaran: **perpanjang** token, jangan ganti (lihat §2) | perbaikan perilaku | `patch_pin_admin.py` (versi 14 Sep) |
| 10 | `GET device-lookup` — nama perangkat dari ANDROID_ID, tanpa NIK | endpoint baru | `patch_device_lookup.py` |

Status per 14 Sep 2026 di repo `https://github.com/it-maj/sto.git` (CI4):

- Sudah ada di `main`: 1, 2 (versi lama), 3, 4, 5, 9.
- Sudah saya port ke branch **`efrino/feat/pin-wajib-device-lookup`**
  (commit `fca33ab`, PR: https://github.com/it-maj/STO/pull/new/efrino/feat/pin-wajib-device-lookup):
  **6, 2b, 10** + `docs/sql/2026-09-14_pin_wajib.sql` + catatan di
  `docs/ci4_sto-README.md`. Tim mspin cukup merge branch itu, jalankan SQL-nya,
  lalu deploy. Skrip Python di bawah hanya untuk deployment CI3 (server 67).

Catatan kompatibilitas: setelah merge, admin yang belum ber-PIN di mspin
tidak bisa login sampai admin lain memberi PIN awal lewat `user-update pin_baru`
(Setting > User di aplikasi). Pastikan minimal satu admin sudah ber-PIN
sebelum deploy.

Butir 1–3 dan 6 membutuhkan empat kolom baru di `users` (lihat §1 dan §6). Ketiga skrip
idempoten: aman dijalankan berulang, dan mencetak `sudah ada` bila tidak
ada yang perlu diubah.
