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

## Tautan iklan untuk demo

Deploy backend pada domain HTTPS yang bisa dibuka perangkat penerima. Tautan seperti
`https://sikos.example.com/iklan/kos/42` menampilkan iklan aktif bernomor 42 di
browser. Android dapat membuka detail yang sama di SiKos setelah domain terverifikasi.

1. Ambil fingerprint SHA-256 sertifikat untuk APK yang benar-benar dipasang di HP.
   Jalankan `gradlew signingReport` dari `mobile/android` dan pilih varian yang
   akan dipasang. Isi `SIKOS_LINK_CERT_SHA256` di environment backend. Jika ada
   beberapa sertifikat yang memang dipakai tim, pisahkan fingerprint dengan koma.
2. Pastikan `https://sikos.example.com/.well-known/assetlinks.json` mengembalikan
   JSON dengan HTTP 200 tanpa redirect pada domain tersebut.
3. Bangun ulang APK dari `mobile` dengan domain HTTPS yang sama.

   ```powershell
   flutter build apk --release --dart-define=API_URL=https://sikos.example.com --dart-define=SIKOS_LINK_ORIGIN=https://sikos.example.com
   ```

   Ganti `sikos.example.com` dengan domain deploy. Untuk APK yang didistribusikan
   Google Play dengan Play App Signing, gunakan fingerprint sertifikat app signing
   dari Play Console. Pakai konfigurasi signing tim untuk build publik.
4. Klik **Bagikan info kos** di detail, lalu kirim link ke kanal pilihan. Uji
   tautannya pada Android yang memasang APK, sebelum dan sesudah login. Uji juga
   di browser atau HP tanpa APK untuk melihat halaman web iklan yang sama.

Build lokal tanpa `SIKOS_LINK_ORIGIN` tetap membagikan ringkasan dan tautan Maps.
