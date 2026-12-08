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
- Pembuatan embedding FaceNet dan perbandingan template wajah pemilik pada
  mode pilot, dengan template dikaitkan langsung ke record kendaraan.
- Pencatatan keputusan izinkan atau tinjau, termasuk komentar petugas.

## Alur pemeriksaan

1. Petugas masuk ke aplikasi melalui login normal atau mode pilot.
2. Petugas mengambil atau memilih foto kendaraan.
3. Aplikasi mendeteksi plat dan menampilkan hasil OCR. Petugas memilih tindakan
   pemeriksaan pada plat yang ingin dicek.
4. Setelah pemeriksaan plat selesai, petugas dapat mengambil atau memilih foto
   wajah. Foto langsung dianalisis di layar pemeriksaan; pada mode pilot,
   embedding FaceNet juga langsung dibandingkan dengan template pemilik.
5. Hasil kendaraan/pemilik dan status wajah ditampilkan jika tersedia.
6. Tombol **Izinkan** aktif otomatis jika plat berstatus aktif/cocok dan
   pencocokan wajah berhasil. Keputusan ini dapat disimpan tanpa komentar
   tambahan karena sistem mencatat alasan kecocokan otomatis.
7. Jika ada syarat yang belum terpenuhi, petugas dapat memilih **Tinjau**.
   Komentar yang diisi dapat disimpan sebagai keputusan tinjau atau digunakan
   untuk mengaktifkan **Izinkan** secara manual. Keputusan manual tetap dicatat
   bersama komentar petugas.

### Perbedaan mode normal dan pilot

| Mode | Login dan data | Pencocokan wajah |
| --- | --- | --- |
| Normal | Login dan pemeriksaan plat dilakukan melalui backend. | Aplikasi saat ini memeriksa kualitas wajah secara lokal. Pencocokan identitas memerlukan dukungan backend yang mengembalikan `face_match_status: match`. |
| Pilot | Login dan data kendaraan beserta identitas pemiliknya disimpan lokal dalam satu record SQLite. | FaceNet membandingkan embedding yang sudah dikurangi rata-ratanya (centered cosine similarity) dengan template yang dikaitkan ke kendaraan di secure storage perangkat. Ambang awal adalah `0.75`. |

Di administrasi pilot, pemilik tidak lagi dikelola pada tab terpisah. Form
kendaraan memuat nomor plat, jenis/model kendaraan, referensi dan nama pemilik,
serta status pemilik. Migrasi dari database pilot versi lama menyalin data
pemilik yang relasinya jelas. Template wajah lama yang relasinya jelas
dipindahkan ke setiap record kendaraan terkait dan key lama baru dihapus
setelah semua salinan berhasil. Relasi lama yang ambigu tidak dipilih otomatis;
kendaraan tersebut perlu dilengkapi atau ditinjau admin sebelum dianggap
terdaftar. Mode normal tidak diubah karena model data dan backend-nya berada di
luar repository ini.

Respons API normal dapat menyertakan `owner_name`, `vehicle_type`, dan
`vehicle_model` agar detail tersebut ditampilkan. Jika field tidak dikirim,
detail ditampilkan sebagai belum tersedia.

> **Catatan:** Ambang FaceNet `0.75` adalah nilai awal untuk uji pilot, bukan
> ambang yang sudah dikalibrasi untuk penggunaan produksi. Skor dihitung setelah
> mengurangi bias rata-rata pada output model yang nonnegatif, agar cosine
> similarity mentah tidak menggelembungkan skor untuk wajah berbeda. Validasi
> dengan data uji yang representatif sebelum mengandalkannya untuk keputusan
> akses.

## Akun dan data demo mode pilot

Database pilot membuat akun serta data demo saat pertama kali dibuka:

| Peran | Username | Password |
| --- | --- | --- |
| Admin pilot | `admin` | `password123` |
| Petugas pilot | `petugas` | `password123` |

Data demo juga memuat kendaraan plat `B 1234 XYZ` dengan data pemilik
`Pengguna Demo` pada record kendaraan yang sama. Untuk mengaktifkan pencocokan
otomatis, admin pilot perlu mendaftarkan template wajah pemilik melalui menu
kendaraan pada halaman administrasi.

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
- `facenet.tflite` — model embedding wajah untuk mode pilot
- `labels.txt` — label model deteksi

Logo aplikasi berada di `assets/Lambang_Universitas_Negeri_Medan.png`.

## Menjalankan pemeriksaan proyek

Pastikan Flutter SDK tersedia, lalu jalankan dari root repository:

```bash
flutter pub get
flutter analyze
flutter test
```

Mode normal memerlukan backend yang dapat dijangkau. Konfigurasi default API
adalah `http://10.0.2.2:8000/api/v1`, yaitu alamat host dari Android Emulator.
Untuk mengubah URL API atau ID gerbang, berikan Dart defines saat menjalankan
atau membangun aplikasi:

```bash
flutter run --dart-define=API_BASE_URL=https://server.example/api/v1 --dart-define=GATE_ID=GATE-DEMO-01
```

Gunakan HTTPS untuk server produksi. Argumen tersebut hanya berlaku jika
perintah Flutter yang digunakan meneruskannya. Kerangka Android untuk build
GitHub dibuat oleh workflow; untuk menjalankan aplikasi langsung di perangkat
lokal, siapkan terlebih dahulu platform Android Flutter.

API normal yang digunakan aplikasi mencakup login (`POST /auth/token`),
verifikasi sesi (`GET /auth/me`), pemeriksaan gerbang (`POST /gate/checks`),
dan pencatatan keputusan (`POST /gate/checks/{check_id}/decision`). Workflow
GitHub saat ini membangun dengan konfigurasi default; jika backend berada di
alamat lain, teruskan Dart defines tersebut pada langkah build workflow.

## Build APK di GitHub Actions

Workflow ada di `.github/workflows/build_apk.yml`. Workflow berjalan saat push
ke branch `main` atau `pilot/offline-sqlite`, atau dapat dijalankan manual:

1. Buka tab **Actions** di repository GitHub.
2. Pilih **Build Android APK (Sistem Identifikasi Kendaraan)**.
3. Klik **Run workflow** dan pilih branch yang ingin dibangun.
4. Setelah selesai, unduh artifact `sistem-identifikasi-kendaraan-apk`.

Workflow menggunakan Flutter 3.24.5, JDK 17, Android compile SDK 35, dan
membangun APK ARM64. Kerangka platform Android dibuat saat workflow berjalan;
folder `android/` tidak disimpan di repository. APK workflow menggunakan debug
signing sehingga cocok untuk uji coba, bukan untuk distribusi produksi.

## Struktur repository

```text
assets/
  models/                  Model TFLite dan label
  Lambang_Universitas...   Logo aplikasi
lib/
  main.dart                  Entry point dan penghubung alur aplikasi
  app/                       Branding, konfigurasi, dan splash
  features/
    admin/                   Administrasi registrasi normal
    auth/                    Login normal dan penyimpanan sesi
    face/                    Pengambilan, deteksi, dan embedding wajah
    gate/                    API dan model pemeriksaan gerbang
    pilot/                   Administrasi, SQLite, dan template pilot
    plate/                   Parsing teks plat
test/
  plate_text_parser_test.dart Tes parser plat
android_config/            Manifest dan konfigurasi Android untuk workflow
.github/workflows/         Build APK otomatis
```
