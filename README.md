# SiKos

Aplikasi Android dengan Login, Beranda, pencarian kos, booking, pembayaran, komplain, serta Ulasan & Rating. Backend memakai Express dan TiDB Cloud. Navigasi kelima modul tersedia melalui Beranda; modul ulasan mencakup pengelolaan ulasan dan foto kamera, statistik rating, penelusuran ulasan, deteksi duplikat, dan perbandingan kualitas antarkos.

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

Backend, migrasi, repositori, dan halaman Flutter kelima modul sudah terhubung melalui `mobile/lib/ui/home/widgets/sikos_shell.dart`. Pintasan **Ulasan** membuka halaman **Ulasan & Rating**, sedangkan notifikasi modul ulasan tetap membuka **Ulasan saya**. Navigasi katalog, booking, tagihan, komplain, favorit, notifikasi lokal, dan tautan iklan mengikuti integrasi `main`.

Jalankan `npm.cmd test` dari `backend` dan `flutter test` dari `mobile` untuk pengujian fondasi.

### Modul M5: Ulasan & Rating

Setelah login, pilih **Ulasan** pada Akses cepat di Beranda. Halaman **Ulasan & Rating** menyediakan akses ke **Ulasan saya**, daftar kos untuk membaca ulasan, dan **Bandingkan kos**.

- **Pengelolaan ulasan dan rating** mencakup tambah, lihat, ubah, dan hapus ulasan. Booking yang masa sewanya sudah berakhir muncul pada **Belum diulas**. Form menerima rating 1–5, komentar 10–500 karakter, dan satu foto JPG/PNG maksimum 3 MB dari **Kamera** atau **Galeri**. Foto dapat dipratinjau sebelum dikirim.
- **Statistik rating** menampilkan rata-rata, jumlah ulasan, dan distribusi bintang untuk seluruh ulasan kos.
- **Penelusuran ulasan** mencakup pencarian isi, filter bintang, dan pengurutan terbaru/tertinggi/terendah. Tekan cari atau tombol pencarian keyboard; **Hapus pencarian** menghapus kata kunci. Statistik tetap menghitung seluruh ulasan kos.
- **Deteksi komentar duplikat** menolak komentar identik dari pengguna yang sama pada kos yang sama, termasuk pada booking berbeda. Huruf besar/kecil dan spasi berulang diabaikan. Komentar ulasan itu sendiri dikecualikan saat diedit. Penolakan ditampilkan tanpa menghapus isian form.
- **Perbandingan kualitas antarkos** tersedia ketika minimal dua kos tersedia. Pilih dua kos berbeda lalu tekan **Bandingkan sekarang**. Hasil memuat rata-rata rating, jumlah ulasan, jumlah dan persentase ulasan positif (bintang 4–5), selisih rating, serta selisih persentase positif dalam poin persentase. Rating dibulatkan dua desimal dan persentase satu desimal; penentuan rating lebih tinggi mengikuti angka yang ditampilkan. Rating yang sama ditandai seri. Kos tanpa ulasan memiliki rating/persentase kosong dan kesimpulan perbandingan baru tersedia ketika kedua kos memiliki ulasan. Pilihan kos yang berubah menghapus hasil lama; daftar ulasan masing-masing kos dapat dibuka dari hasil perbandingan.

Alur implementasi: halaman Flutter → view model → repository → API Express → tabel TiDB `ulasan` dan `ulasan_foto`. Pencarian memakai parameter opsional `q` pada `GET /api/reviews/property/:id`. Perbandingan memakai `GET /api/reviews/compare?first=1&second=2`, dengan satu kueri agregasi untuk seluruh ulasan dua kos aktif. Tambahan M5 tidak membutuhkan migrasi atau paket runtime baru.

Pengingat otomatis melalui Firebase Cloud Messaging (FCM) ditunda. Logika pengingat backend dan notifikasi lokal dari `main` tetap tersedia; pengiriman melalui Firebase belum diimplementasikan.

Pengujian M5 mencakup navigasi setelah login, pencarian bersama filter/pengurutan, penolakan duplikat saat tambah/ubah, serta kamera dan unggah foto dengan plugin yang disimulasikan. Perbandingan diuji untuk lebih dari 100 ulasan, hasil seri, kos tanpa ulasan, kos tidak aktif, perubahan setelah CRUD, pilihan kos yang berbeda, gagal/coba lagi, dan layar selebar 320 piksel. Tes backend ulasan memakai SQLite di memori; koneksi/penguncian TiDB dan perangkat kamera Android perlu diuji langsung pada lingkungan terkait.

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
