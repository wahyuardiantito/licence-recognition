# Sistem Identifikasi Kendaraan

Aplikasi Flutter untuk membantu petugas kampus mengidentifikasi kendaraan dari
plat nomor, memeriksa data registrasi, dan melakukan pemeriksaan wajah pada
mode pilot lokal.

## Fitur

- Deteksi kendaraan dan plat nomor menggunakan model TensorFlow Lite.
- Pembacaan serta normalisasi teks plat nomor dengan Google ML Kit Text
  Recognition.
- Login petugas melalui API normal atau database lokal mode pilot.
- Administrasi petugas serta data kendaraan yang menyimpan identitas pemilik
  dalam satu record pada mode pilot.
- Deteksi kualitas wajah dengan Google ML Kit Face Detection.
- Pembuatan embedding FaceNet-512 (float, 160×160) dan perbandingan template
  wajah pemilik pada mode pilot, dengan template dikaitkan langsung ke record
  kendaraan.
- Pencatatan keputusan izinkan atau tinjau, termasuk komentar petugas.

## Alur pemeriksaan

1. Petugas masuk ke aplikasi melalui login normal atau mode pilot.
2. Petugas mengambil atau memilih foto kendaraan.
3. Aplikasi mendeteksi plat dan menampilkan hasil OCR. Petugas memilih tindakan
   pemeriksaan pada plat yang ingin dicek.
4. Setelah pemeriksaan plat selesai, petugas dapat mengambil atau memilih foto
   wajah. Foto langsung dianalisis di layar pemeriksaan; pada mode pilot,
   embedding FaceNet-512 juga langsung dibandingkan dengan template pemilik.
5. Hasil kendaraan/pemilik dan status wajah ditampilkan jika tersedia.
6. Tombol **Izinkan** aktif otomatis jika plat terdaftar dan wajah cocok dengan
   template pemilik pada mode pilot. Jika skor wajah di bawah ambang atau
   template belum tersedia, petugas dapat memilih **Tinjau**.
7. Jika ada syarat yang belum terpenuhi, petugas dapat memilih **Tinjau**.
   Komentar yang diisi dapat disimpan sebagai keputusan tinjau atau digunakan
   untuk mengaktifkan **Izinkan** secara manual. Keputusan manual tetap dicatat
   bersama komentar petugas.

### Perbedaan mode normal dan pilot

| Mode | Login dan data | Pencocokan wajah |
| --- | --- | --- |
| Normal | Login dan data registrasi melalui backend. | Aplikasi membuat embedding FaceNet-512 dengan pipeline yang sama seperti pilot, lalu backend membandingkannya dengan template pemilik memakai cosine similarity dan ambang `0.70`. Foto wajah tidak disimpan. |
| Pilot | Login dan data kendaraan beserta identitas pemiliknya disimpan lokal dalam satu record SQLite. | Embedding FaceNet-512 dibandingkan lokal dengan template pemilik memakai cosine similarity. Ambang `0.70`. |

Di administrasi pilot, pemilik tidak lagi dikelola pada tab terpisah. Form
kendaraan memuat nomor plat, jenis/model kendaraan, referensi dan nama pemilik,
serta status pemilik. Migrasi dari database pilot versi lama menyalin data
pemilik yang relasinya jelas. Template wajah lama yang relasinya jelas
dipindahkan ke setiap record kendaraan terkait dan key lama baru dihapus
setelah semua salinan berhasil. Relasi lama yang ambigu tidak dipilih otomatis;
kendaraan tersebut perlu dilengkapi atau ditinjau admin sebelum dianggap
terdaftar. Backend mode normal berada di folder `backend/`.

Respons API normal dapat menyertakan `owner_name`, `vehicle_type`, dan
`vehicle_model` agar detail tersebut ditampilkan. Jika field tidak dikirim,
detail ditampilkan sebagai belum tersedia.

> **Catatan model wajah:** Aplikasi memakai `facenet_512.tflite` (FaceNet-512,
> bobot int8 *dynamic-range quantization* dengan input/output `float32`,
> `[1,160,160,3]` → `[1,512]`). Yang penting, output model ini bertanda
> (*signed*) dan bukan tensor `uint8`, sehingga cosine similarity dapat
> membedakan wajah. Sebelum masuk ke model, wajah diselaraskan memakai landmark
> mata, dipotong ke 160×160, lalu di-*prewhiten* (mean/std per gambar) dan
> embedding hasilnya di-L2-normalize. Cosine similarity dipakai untuk
> membandingkan template. Ambang awal `0.70` mengacu pada ambang cosine distance
> DeepFace (`0.30`), sedangkan repo asal model memakai ambang cosine `0.30` untuk
> pipeline prewhiten yang sama. Karena rentang skor bergantung pada preprocessing
> dan data uji, ambang `0.70` **wajib dikalibrasi** dengan pasangan wajah cocok
> dan tidak cocok yang representatif sebelum dipakai untuk keputusan akses.
> Untuk kalibrasi, catat skor **Kemiripan wajah** pada log pemeriksaan untuk
> pasangan foto orang yang sama dan orang yang berbeda, lalu pilih ambang yang
> memisahkan kedua kelompok. Template dari model lama otomatis dianggap tidak
> valid dan perlu didaftarkan ulang.

## Akun dan data demo mode pilot

Database pilot membuat akun serta data demo saat pertama kali dibuka:

| Peran | Username | Password |
| --- | --- | --- |
| Admin pilot | `admin` | `password123` |
| Petugas pilot | `petugas` | `password123` |

Data demo juga memuat kendaraan plat `B 1234 XYZ` dengan data pemilik
`Pengguna Demo` pada record kendaraan yang sama. Untuk mengaktifkan pencocokan
otomatis, admin pilot perlu mendaftarkan template wajah pemilik melalui menu
kendaraan pada halaman administrasi. Karena model wajah berganti, template yang
dibuat dengan versi sebelumnya tidak dipakai dan perlu didaftarkan ulang.

**Akun dan password tersebut hanya untuk demo lokal.** Jangan gunakan password
demo atau penyimpanan akun pilot saat menerapkan sistem produksi. Database pilot
disimpan di perangkat; embedding wajah disimpan di secure storage. Mintalah
persetujuan pemilik sebelum mendaftarkan template wajah dan hapus template jika
tidak lagi diperlukan.

## Teknologi

- Flutter / Dart
- TensorFlow Lite (`tflite_flutter`)
- Google ML Kit Text Recognition dan Face Detection
- SQLite (`sqflite`) untuk data pilot lokal
- Secure Storage untuk token dan template wajah

Model aplikasi berada di `assets/models/`:

- `best.tflite` — model deteksi kendaraan/plat
- `facenet_512.tflite` — model embedding wajah FaceNet-512 untuk mode pilot
- `labels.txt` — label model deteksi

Logo aplikasi berada di `assets/Lambang_Universitas_Negeri_Medan.png`.

### Atribusi model FaceNet

`facenet_512.tflite` diambil dari
[`shubham0204/FaceRecognition_With_FaceNet_Android`](https://github.com/shubham0204/FaceRecognition_With_FaceNet_Android)
dengan lisensi Apache-2.0. Model ini merupakan FaceNet-512 berbasis
InceptionResnetV1 (DeepFace). Atribusi lisensi perlu dipertahankan saat
mendistribusikan aplikasi.

## Menjalankan pemeriksaan proyek

Pastikan Flutter SDK tersedia, lalu jalankan dari root repository:

```bash
flutter pub get
flutter analyze
flutter test
```

## Backend lokal

Backend FastAPI/SQLite berada di `backend/`. Tersedia health check, login token,
pengelolaan petugas, registrasi pemilik/kendaraan, template wajah pemilik,
pemeriksaan gerbang dengan rekomendasi otomatis dan keputusan petugas, serta web
admin di `http://localhost:8080/admin` untuk memantau dan mengelola data.
Aktivitas admin di aplikasi dan web tercatat pada audit log yang sama.

Login aplikasi menerima akun petugas (role `operator`) dan akun admin
(role `registry_admin`). Petugas masuk ke layar pemeriksaan gerbang; admin masuk
ke konsol admin di aplikasi dengan data yang sama seperti web admin. Template
wajah pemilik didaftarkan dari HP melalui konsol admin: embedding dibuat di
perangkat dan hanya vektor template yang dikirim ke backend.

URL server yang diubah melalui menu **Konfigurasi Server** disimpan dan dipakai
lagi saat aplikasi dibuka berikutnya.

Mode normal memerlukan backend yang dapat dijangkau. Konfigurasi default API
adalah `http://10.0.2.2:8080/api/v1`, yaitu alamat host dari Android Emulator.
Untuk menjalankan dari perangkat fisik, ganti dengan IP LAN komputer:

```bash
flutter run --dart-define=API_BASE_URL=http://192.168.1.85:8080/api/v1 --dart-define=GATE_ID=GATE-DEMO-01
```

Gunakan HTTPS untuk server produksi. Argumen tersebut hanya berlaku jika
perintah Flutter yang digunakan meneruskannya. Kerangka Android untuk build
GitHub dibuat oleh workflow; untuk menjalankan aplikasi langsung di perangkat
lokal, siapkan terlebih dahulu platform Android Flutter.

API normal yang digunakan aplikasi mencakup login (`POST /auth/token`),
verifikasi sesi (`GET /auth/me`), pemeriksaan gerbang (`POST /gate/checks`),
pencocokan wajah (`POST /gate/checks/{check_id}/face-match`), dan pencatatan
keputusan (`POST /gate/checks/{check_id}/decision`).

Nilai `API_BASE_URL` dan `GATE_ID` tertanam saat build. APK dari GitHub Actions
memakai input workflow atau repository variable, sehingga tidak perlu mengubah
kode untuk mengganti alamat backend.

## Build APK di GitHub Actions

Workflow ada di `.github/workflows/build_apk.yml`. Workflow berjalan saat push
ke branch `main` atau `pilot/offline-sqlite`, atau dapat dijalankan manual:

1. Buka tab **Actions** di repository GitHub.
2. Pilih **Build Android APK (Sistem Identifikasi Kendaraan)**.
3. Klik **Run workflow**.
4. **api_base_url** boleh diisi bila ingin menimpa sementara, misalnya
   `http://192.168.1.85:8080/api/v1`. Kosongkan untuk memakai repository
   variable atau default workflow.
5. Setelah selesai, unduh artifact `sistem-identifikasi-kendaraan-apk`.

Input **api_base_url** dan **gate_id** sengaja dibiarkan kosong agar tidak
menimpa repository variable. Bila dikosongkan, workflow memakai repository
variable, lalu default di workflow (`http://192.168.1.85:8080/api/v1` dan
`GATE-DEMO-01`), sehingga build otomatis dari push juga langsung menunjuk ke
backend LAN tersebut. Untuk menghindari mengisi input setiap kali, set
repository variable di **Settings → Secrets and variables → Actions → Variables**:

- `API_BASE_URL` — contoh `http://192.168.1.85:8080/api/v1`
- `GATE_ID` — contoh `GATE-DEMO-01`

Urutan prioritas: input `workflow_dispatch` → repository variable → default di
workflow. Nilai divalidasi harus diawali `http://` atau `https://`, dan build
gagal dengan pesan jelas bila kosong atau salah format.

Workflow menggunakan Flutter 3.24.5, JDK 17, Android compile SDK 35, dan
membangun APK ARM64. Kerangka platform Android dibuat saat workflow berjalan;
folder `android/` tidak disimpan di repository. APK workflow menggunakan debug
signing sehingga cocok untuk uji coba, bukan untuk distribusi produksi.

Catatan penting untuk HP fisik:

- Alamat backend harus IP LAN komputer yang menjalankan server, **bukan**
  `10.0.2.2` (khusus emulator) dan bukan `localhost`.
- HP dan komputer harus di Wi-Fi yang sama, dan port 8080 harus diizinkan
  Windows Firewall untuk profil Private.
- IP DHCP dapat berubah. Bila berubah, jalankan ulang workflow dengan
  `api_base_url` baru, atau gunakan IP statis/reservasi DHCP di router.

## Struktur repository

```text
assets/
  models/                  Model TFLite dan label
  Lambang_Universitas...   Logo aplikasi
lib/
  main.dart                  Entry point dan penghubung alur aplikasi
  app/                       Branding, konfigurasi server, dan splash
  features/
    admin/                   Konsol admin (API, model, dan tab data)
    auth/                    Login dan penyimpanan sesi
    face/                    Pengambilan, deteksi, dan embedding wajah
    gate/                    API dan model pemeriksaan gerbang
    pilot/                   Administrasi, SQLite, dan pemeriksaan pilot
    plate/                   Parsing teks plat
test/
  plate_text_parser_test.dart Tes parser plat
  pilot_face_match_policy_test.dart Tes kebijakan izin wajah pilot
  pilot_face_similarity_test.dart Tes metrik cosine embedding wajah
  server_config_test.dart  Tes pembentukan URL health server
android_config/            Manifest dan konfigurasi Android untuk workflow
.github/workflows/         Build APK otomatis
```
