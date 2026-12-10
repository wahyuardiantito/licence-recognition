# Backend Sistem Identifikasi Kendaraan

Backend tahap awal menyediakan health check, SQLite, login berbasis access token,
profil sesi, pengelolaan akun petugas oleh admin, registrasi pemilik dan
kendaraan, pendaftaran template wajah pemilik, serta pemeriksaan gerbang dengan
rekomendasi otomatis dan keputusan petugas. Tersedia juga **web admin**
server-rendered di `/admin` untuk memantau dan mengelola data, serta audit log
aktivitas admin yang dipakai bersama oleh aplikasi dan web.

## Prasyarat

- Python 3.11 atau lebih baru
- Android dan komputer berada pada jaringan lokal yang sama untuk pengujian HP

## Menyiapkan dan menjalankan di Windows PowerShell

```powershell
cd backend
py -3 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
Copy-Item .env.example .env
# Edit .env: set JWT_SECRET_KEY (>=32 characters). Bootstrap admin defaults to
# username "admin" and password "admin123" (minimum 8 characters); change it
# after the first login.
python -m app.main
```

Login web admin: `http://localhost:8080/admin` dengan username **admin** dan
password admin123. Akun ini hanya dibuat saat database masih kosong.

Di PowerShell, kunci acak bisa dibuat dengan:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

Admin awal hanya dibuat jika `BOOTSTRAP_ADMIN_USERNAME` dan
`BOOTSTRAP_ADMIN_PASSWORD` diisi sebelum pertama kali menjalankan server. Sesudah
admin pertama tersedia, kosongkan dua bootstrap value; startup tidak akan
mereset atau mengganti password admin yang sudah ada.

Jika perintah `py` tidak tersedia, pasang Python 3.11+ lalu buka terminal baru.
Server mendengarkan di `0.0.0.0:8080`; database dibuat otomatis pada
`backend/data/system.db`.

Buka dokumentasi API di `http://localhost:8080/docs` dan health check di
`http://localhost:8080/api/v1/health`.

## Web admin

Buka `http://localhost:8080/admin` di browser. Halaman ini memakai sesi cookie
terpisah dari API dan hanya menerima akun dengan role `registry_admin`.

- **Ringkasan** menampilkan jumlah pemilik, kendaraan, template wajah aktif,
  pemeriksaan, beserta 25 pemeriksaan terbaru.
- **Pemeriksaan** (`/admin/checks`) mendukung filter plat, rekomendasi, dan
  status keputusan. Detail tiap pemeriksaan menampilkan skor wajah, ambang,
  model/preprocessing, rekomendasi, dan keputusan petugas.
- **Pemilik** (`/admin/persons`) untuk menambah pemilik sekaligus kendaraannya
  dalam satu form, mengubah status, dan membuka detail pemilik. Halaman detail
  memuat form ubah data pemilik, form per kendaraan, form tambah kendaraan,
  template wajah (dapat dinonaktifkan), dan pemeriksaan terbaru.
- **Kendaraan** dan **Petugas** untuk menambah data serta mengubah status.
- **Log Aktivitas** (`/admin/audit`) menampilkan aksi admin dari aplikasi maupun
  web: pembuatan/perubahan pemilik dan kendaraan, petugas, template wajah, dan
  keputusan pemeriksaan.

Tampilan web admin responsif: pada layar kecil sidebar berubah menjadi menu
geser, tabel bisa digulir horizontal, dan form menumpuk vertikal. Setiap aksi
nonaktif/aktifkan meminta konfirmasi, notifikasi sukses/gagal dapat ditutup, dan
halaman kosong menampilkan petunjuk tindakan berikutnya.

Semua form menggunakan token CSRF. Foto wajah tidak pernah ditampilkan atau
disimpan; web admin hanya menampilkan status dan skor. Pendaftaran template
baru dilakukan dari aplikasi petugas di HP oleh admin (embedding dibuat di
perangkat), lalu langsung terlihat di halaman detail pemilik.

Password akun petugas minimal **8 karakter**, sama seperti bootstrap admin.

Smoke test manual terhadap server yang berjalan:

```powershell
python smoke_admin_web.py http://127.0.0.1:8080 <admin-username> <admin-password>
```

## Uji dari Android

- Android Emulator: gunakan `http://10.0.2.2:8080/api/v1` sebagai alamat API.
- HP fisik: gunakan `http://<IP-LAN-komputer>:8080/api/v1`; izinkan port 8080
  pada Windows Firewall untuk jaringan privat.

Gunakan HTTP hanya untuk pengembangan lokal. Produksi memerlukan HTTPS dan
konfigurasi rahasia yang sesuai.

## Tes dasar

```powershell
python -m unittest discover -s tests
```

## Endpoint autentikasi saat ini

- `POST /api/v1/auth/token` — JSON `{"username":"...","password":"..."}`;
  respons mencakup `access_token` dan `token_type`.
- `GET /api/v1/auth/me` — memerlukan `Authorization: Bearer <token>`.
- `GET /api/v1/auth/admin/operators` — daftar petugas (admin saja).
- `POST /api/v1/auth/admin/operators` — buat petugas (admin saja).
- `PATCH /api/v1/auth/admin/operators/{id}` — aktif/nonaktifkan petugas (admin saja).

Peran admin dikirim sebagai `registry_admin` agar cocok dengan pemeriksaan role
aplikasi Flutter yang ada; peran petugas adalah `operator`.

## Endpoint registrasi saat ini

Semua endpoint berikut hanya untuk admin.

- `GET /api/v1/admin/persons` — daftar pemilik.
- `POST /api/v1/admin/persons` — buat pemilik
  (`campus_reference`, `display_name`).
- `PATCH /api/v1/admin/persons/{id}` — ubah pemilik
  (`campus_reference`, `display_name`, `status`).
- `GET /api/v1/admin/persons/{id}` — detail pemilik beserta semua kendaraannya
  (`person`, `vehicles`).
- `POST /api/v1/admin/registrations` (201) — buat pemilik sekaligus (opsional)
  kendaraannya dalam **satu transaksi atomik** (`campus_reference`,
  `display_name`, `plate_number` opsional, `vehicle_type` opsional,
  `vehicle_model` opsional). Plat duplikat/invalid membatalkan pembuatan pemilik.
- `PATCH /api/v1/admin/registrations/{person_id}` — ubah pemilik dan/atau satu
  kendaraan dalam satu transaksi: `campus_reference`, `display_name`, `status`
  untuk pemilik; `vehicle_id` (kendaraan yang diubah), `plate_number`,
  `vehicle_type`, `vehicle_model` untuk kendaraan. Tanpa `vehicle_id` tetapi
  dengan `plate_number` berarti menambah kendaraan baru bagi pemilik tersebut.
- `GET /api/v1/admin/vehicles` — daftar kendaraan beserta pemiliknya.
- `POST /api/v1/admin/vehicles` — daftar kendaraan
  (`plate_number`, `owner_id`, `vehicle_type`, `vehicle_model`).
- `PATCH /api/v1/admin/vehicles/{id}` — ubah kendaraan, termasuk pemilik
  tunggalnya dan `registration_status`.

Nomor plat dinormalisasi menjadi bentuk seperti `B 1234 XYZ`. Plat yang tidak
valid dan plat duplikat ditolak. Setiap kendaraan wajib memiliki tepat satu
pemilik yang sudah terdaftar (`owner_id`), sementara satu pemilik dapat memiliki
banyak kendaraan.

Tabel `persons` dan `vehicles` tetap terpisah. Endpoint `registrations` hanya
menggabungkan penulisannya dalam satu transaksi: bila salah satu gagal, pemilik
dan kendaraan batal disimpan. Endpoint `persons`/`vehicles` lama tetap tersedia
dengan perilaku yang sama.

## Endpoint template wajah saat ini

Semua endpoint berikut hanya untuk admin dan tidak pernah mengembalikan nilai
embedding. Hanya embedding FaceNet-512 yang dinormalisasi yang diterima; foto
wajah mentah tidak dikirim atau disimpan oleh backend.

- `GET /api/v1/admin/persons/{id}/face-templates` — daftar template pemilik.
- `POST /api/v1/admin/persons/{id}/face-templates` — daftar template
  (`embedding` 512 angka, `model_version`, `preprocessing_version`,
  `consent_confirmed: true`).
- `DELETE /api/v1/admin/persons/{id}/face-templates/{template_id}` —
  menonaktifkan template (tidak menghapus riwayat).

Satu pemilik boleh memiliki beberapa template aktif. Pendaftaran ditolak jika
persetujuan belum dikonfirmasi, dimensi embedding salah, atau vektor nol.

## Endpoint pemeriksaan gerbang saat ini

Endpoint berikut memerlukan Bearer token dan dapat dipakai admin maupun petugas.

- `POST /api/v1/gate/checks` — membuat pemeriksaan
  (`client_check_id`, `gate_id`, `plate_number`, `ocr_confidence`). Nomor plat
  dinormalisasi; `client_check_id` yang dikirim ulang mengembalikan pemeriksaan
  yang sama (idempotensi).
- `POST /api/v1/gate/checks/{id}/face-match` — mencocokkan embedding hasil scan
  dengan semua template aktif pemilik yang kompatibel dengan
  `model_version`/`preprocessing_version`. Foto wajah tidak disimpan.
- `POST /api/v1/gate/checks/{id}/decision` — menyimpan keputusan `allow` atau
  `review`. Keputusan `allow` saat rekomendasi bukan `allow` wajib memiliki
  `reason`; server menolak dengan kode `review_reason_required` jika kosong.
- `GET /api/v1/gate/checks/{id}` — detail hasil dan keputusan.

## Endpoint konsol admin di aplikasi

Dipakai oleh konsol admin Flutter dan web admin, semuanya hanya untuk admin:

- `GET /api/v1/admin/stats` — jumlah pemilik, kendaraan, petugas aktif, template
  aktif, pemeriksaan, serta 25 pemeriksaan terbaru.
- `GET /api/v1/admin/checks` — riwayat pemeriksaan dengan filter `plate`,
  `recommendation`, `decision`, `limit`, dan `offset`.
- `GET /api/v1/admin/checks/{id}` — detail satu pemeriksaan.
- `GET /api/v1/admin/audit-logs` — audit aktivitas admin dengan filter `action`,
  `actor_id`, `entity_type`, `limit`, dan `offset`.

Audit log mencatat aksi dari aplikasi maupun web: `person.create`,
`person.update`, `person.status`, `vehicle.create`, `vehicle.update`,
`vehicle.status`, `operator.create`, `operator.status`, `face.enroll`,
`face.deactivate`, `check.decision`, dan `auth.admin_login`. Metadata audit tidak
pernah memuat password, token, atau embedding wajah.

Rekomendasi hanya `allow` atau `review`:

- `allow` jika plat valid dan aktif, pemilik aktif, wajah cocok melewati
  `FACE_MATCH_THRESHOLD`, dan `FACE_MODEL_VALIDATED=true`.
- `review` untuk plat tidak dikenal, registrasi/pemilik tidak aktif, wajah belum
  diperiksa, template tidak tersedia atau versinya tidak cocok, wajah tidak
  cocok, atau model belum divalidasi.

Nilai awal `FACE_MATCH_THRESHOLD=0.70` dan `FACE_MODEL_VALIDATED=true`, sama
dengan pipeline pilot: FaceNet-512, prewhiten, embedding L2-normalize, dan
cosine similarity. Tetap kalibrasi ambang dengan pasangan wajah cocok dan tidak
cocok yang representatif sebelum dipakai operasional. Parameter ini dibaca saat
server berjalan, jadi ubah `.env` lalu restart server.
