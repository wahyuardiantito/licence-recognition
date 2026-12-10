# AGENTS.md

Instruksi agen AI untuk repo ini. Tujuan: meminimalkan penggunaan token
(pemborosan input/output saat membaca file dan saat menulis respons).

## Prinsip

- Jawaban singkat, summary-first. Jangan menyalin isi file ke chat.
- Cari dulu dengan search/grep (nama simbol, kelas, fungsi) sebelum membaca file.
- Untuk file besar, baca hanya rentang baris yang relevan (mis. `read` dengan
  offset/limit), bukan seluruh file.

## Workflow untuk mencari kode

1. Cari simbol dengan search/grep (nama kelas, fungsi, endpoint, model).
2. Baca rentang baris yang relevan (offset/limit) untuk konteks terbatas.
3. Jika perlu, baca fungsi atau potongan yang tepat.
4. Jangan membaca seluruh file hanya untuk "memahami".

## Jangan muat atau search di

- `backend/.venv/`, `build/`, `.dart_tool/`, `__pycache__/` (ribuan file
  site-packages / artefak build)
- file binary: `assets/models/*.tflite`, logo PNG
- `backend/data/system.db`
- `backend/.env` (berisi secret)

## File besar - jangan baca penuh

| File | Ukuran |
| --- | --- |
| `lib/main.dart` | ~2010 baris |
| `lib/features/pilot/pilot_admin_page.dart` | ~745 baris |
| `lib/features/admin/admin_page.dart` | ~672 baris |
| `lib/features/pilot/pilot_database.dart` | ~606 baris |
| `lib/features/auth/login_page.dart` | ~344 baris |
| `lib/features/face/face_detection_service.dart` | ~339 baris |
| `backend/app/api/gate.py` | ~341 baris |
| `backend/tests/test_admin_web.py` | ~400 baris |

Untuk file besar, cari simbolnya dulu, lalu baca rentang baris yang relevan.

## Sumber arsitektur

- Flutter: baca `README.md`
- Backend: baca `backend/README.md`

Jangan menggandakan isi README; rujuk saja. README dan backend/README adalah
fakta tunggal; jangan mengekstrak ulang penjelasan dari README.

## Verifikasi

Gunakan perintah untuk verifikasi, bukan membaca seluruh file:
- Flutter: `flutter analyze`, `flutter test`
- Backend: `python -m unittest discover -s tests` dari folder `backend/`

## Bentuk respons

- Ringkasan singkat: poin utama, lalu path + baris jika relevan.
- Potongan kode hanya bila perlu, dengan konteks minimal.
