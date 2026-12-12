# SiKos

Fondasi aplikasi Android yang berisi dua halaman Flutter, yaitu Login dan Beranda, serta backend Express dengan TiDB Cloud. Form pendaftaran tersedia di halaman Login. Beranda memuat rekomendasi kos dari API. Pintasan modul di Beranda menampilkan pesan sampai halaman modul Flutter dipasang.

## Backend

Siapkan Node.js 22 atau lebih baru. Buka terminal dari folder ini lalu jalankan:

```powershell
Set-Location backend
Copy-Item .env.example .env
npm.cmd ci --ignore-scripts
```

Isi konfigurasi `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, dan `DB_PASSWORD` di `.env` berdasarkan layanan TiDB Cloud. Gunakan port database 4000 dan `DB_SSL=true`. Simpan sertifikat CA layanan di `backend/certs/ca.pem`. Gunakan port API 3000 agar sesuai dengan alamat bawaan Flutter di emulator.

```powershell
# Jalankan migrasi saat memakai database baru atau skemanya belum siap.
npm.cmd run migrate
npm.cmd start
```

Untuk demo verifikasi bukti bayar, isi `SIMULASI_USER_IDS` dengan ID penyewa demo yang diizinkan.

Buka `http://127.0.0.1:3000/health` untuk memeriksa koneksi. Gunakan akun penyewa yang sudah terdaftar atau buat akun dari halaman Login.

## Flutter

Siapkan Flutter dengan Dart 3.13.3 atau versi kompatibel, Android SDK, dan perangkat Android atau emulator. Buka terminal baru dari folder ini.

```powershell
Set-Location mobile
flutter pub get
flutter run
```

Emulator Android memakai URL bawaan `http://10.0.2.2:3000`. Untuk perangkat fisik yang terhubung via ADB, jalankan `adb reverse tcp:3000 tcp:3000`, lalu `flutter run --dart-define=API_URL=http://127.0.0.1:3000`.

## Integrasi modul

Backend dan migrasi kelima modul sudah tersedia. Tambahkan repositori data dan halaman Flutter sesuai pembagian tim. Sambungkan navigasi di `mobile/lib/ui/home/widgets/sikos_shell.dart` setelah modul masuk.

Jalankan `npm.cmd test` dari `backend` dan `flutter test` dari `mobile` untuk pengujian fondasi.
