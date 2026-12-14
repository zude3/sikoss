# SiKos

Aplikasi Android dengan Login, Beranda, pencarian kos, booking, pembayaran, komplain, serta Ulasan & Rating. Backend memakai Express dan TiDB Cloud. Navigasi kelima modul tersedia melalui Beranda; modul ulasan mencakup pengelolaan ulasan dan foto kamera, statistik rating, penelusuran ulasan, deteksi duplikat, dan perbandingan kualitas antarkos.

## Instal APK Android

File [app-release.apk](app-release.apk) tersedia di root repo. Setelah clone, salin file ini ke HP Android, buka, lalu pilih **Instal**. Jika Android meminta izin, pilih **Izinkan dari sumber ini** untuk aplikasi yang membuka APK.

APK demo sudah terhubung ke backend SiKos di Railway. Gunakan internet dan masuk dengan akun penyewa yang sudah terdaftar.

## Backend

Siapkan Node.js 24.12.0 atau lebih baru, sesuai kebutuhan dependensi Firebase pada lockfile. Buka terminal dari folder ini lalu jalankan:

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

Backend, migrasi, repositori, dan halaman Flutter kelima modul sudah terhubung melalui `mobile/lib/ui/home/widgets/sikos_shell.dart`. Pintasan **Ulasan** membuka halaman **Ulasan & Rating**, sedangkan notifikasi ulasan membuka formulir untuk booking terkait setelah pemeriksaan kepemilikan dan kelayakan. Navigasi katalog, booking, tagihan, komplain, favorit, dan tautan iklan mengikuti integrasi `main`.

Jalankan `npm.cmd test` dari `backend` dan `flutter test` dari `mobile` untuk pengujian fondasi.

### Modul M5: Ulasan & Rating

Setelah login, pilih **Ulasan** pada Akses cepat di Beranda. Halaman **Ulasan & Rating** menyediakan akses ke **Ulasan saya**, daftar kos untuk membaca ulasan, dan **Bandingkan kos**.

- **Pengelolaan ulasan dan rating** mencakup tambah, lihat, ubah, dan hapus ulasan. Booking yang masa sewanya sudah berakhir muncul pada **Belum diulas**. Form menerima rating 1–5, komentar 10–500 karakter, dan satu foto JPG/PNG maksimum 3 MB dari **Kamera** atau **Galeri**. Foto dapat dipratinjau sebelum dikirim.
- **Statistik rating** menampilkan rata-rata, jumlah ulasan, dan distribusi bintang untuk seluruh ulasan kos.
- **Penelusuran ulasan** mencakup pencarian isi, filter bintang, dan pengurutan terbaru/tertinggi/terendah. Tekan cari atau tombol pencarian keyboard; **Hapus pencarian** menghapus kata kunci. Statistik tetap menghitung seluruh ulasan kos.
- **Deteksi komentar duplikat** menolak komentar identik dari pengguna yang sama pada kos yang sama, termasuk pada booking berbeda. Huruf besar/kecil dan spasi berulang diabaikan. Komentar ulasan itu sendiri dikecualikan saat diedit. Penolakan ditampilkan tanpa menghapus isian form.
- **Perbandingan kualitas antarkos** tersedia ketika minimal dua kos tersedia. Pilih dua kos berbeda lalu tekan **Bandingkan sekarang**. Hasil memuat rata-rata rating, jumlah ulasan, jumlah dan persentase ulasan positif (bintang 4–5), selisih rating, serta selisih persentase positif dalam poin persentase. Rating dibulatkan dua desimal dan persentase satu desimal; penentuan rating lebih tinggi mengikuti angka yang ditampilkan. Rating yang sama ditandai seri. Kos tanpa ulasan memiliki rating/persentase kosong dan kesimpulan perbandingan baru tersedia ketika kedua kos memiliki ulasan. Pilihan kos yang berubah menghapus hasil lama; daftar ulasan masing-masing kos dapat dibuka dari hasil perbandingan.
- **Pengingat otomatis memberikan ulasan melalui FCM** tersedia untuk booking `disetujui`/`selesai` yang tanggal akhir sewanya sudah tercapai dan belum diulas. Backend membuat satu notifikasi dan satu antrean push per booking. Pengingat lama yang belum memiliki antrean push juga disertakan. Worker memeriksa ulang kelayakan sebelum mengirim; jika perangkat belum terdaftar, pengiriman menunggu dan dicoba lagi. Notifikasi yang diketuk membuka formulir booking terkait, termasuk setelah login dari aplikasi yang sebelumnya tertutup. Jika booking sudah diulas atau tidak lagi memenuhi syarat, aplikasi menampilkan penjelasan dan akses ke Ulasan saya.

Alur implementasi: halaman Flutter → view model → repository → API Express → tabel TiDB `ulasan` dan `ulasan_foto`. Pencarian memakai parameter opsional `q` pada `GET /api/reviews/property/:id`. Perbandingan memakai `GET /api/reviews/compare?first=1&second=2`, dengan satu kueri agregasi untuk seluruh ulasan dua kos aktif. Pengingat memakai layanan FCM bersama dan tabel `notifications`, `fcm_devices`, serta `fcm_outbox` dari migrasi `060_fcm_devices.sql` dan `070_fcm_outbox.sql` yang sudah ada di `main`.

Pengiriman otomatis dijalankan backend saat `npm start` aktif. Jadwal pemeriksaan mengikuti `SIM_POLL_SECONDS` (bawaan 10 detik). Ketika aplikasi terbuka, pesan FCM ditampilkan melalui kanal notifikasi Android yang sudah ada; saat aplikasi berada di latar belakang, tampilan pesan ditangani FCM. Pembaruan antrean yang berhasil disimpan bersifat idempoten. Pengiriman jaringan tetap mengikuti retry FCM, sehingga hasil `sent` berarti permintaan pengiriman berhasil diterima layanan, bukan jaminan notifikasi sudah dibaca pengguna.

Pengujian M5 mencakup navigasi setelah login, pencarian bersama filter/pengurutan, penolakan duplikat saat tambah/ubah, serta kamera dan unggah foto dengan plugin yang disimulasikan. Perbandingan diuji untuk lebih dari 100 ulasan, hasil seri, kos tanpa ulasan, kos tidak aktif, perubahan setelah CRUD, pilihan kos yang berbeda, gagal/coba lagi, dan layar selebar 320 piksel. Tes backend ulasan memakai SQLite di memori; koneksi/penguncian TiDB dan perangkat kamera Android perlu diuji langsung pada lingkungan terkait.

## Konfigurasi Firebase untuk pengingat ulasan

### 1. Gunakan proyek Firebase tim

Di [Firebase Console](https://console.firebase.google.com/), buka proyek **sikos-tb**. Pada **Project settings → General → Your apps**, pastikan aplikasi Android mempunyai package name **id.sikos.sikos**. Repo sudah menyertakan `mobile/android/app/google-services.json`, `mobile/lib/firebase_options.dart`, dan inisialisasi Firebase. Data booking tetap memakai TiDB; aturan pengingat dijalankan Express.

Apabila tim mengganti proyek, sesuaikan konfigurasi dari direktori `mobile` melalui `firebase login` dan `flutterfire configure --project=ID_PROYEK_TIM --platforms=android`. Paket Firebase sudah tercantum dalam `pubspec.yaml`. Ikuti [panduan FlutterFire](https://firebase.google.com/docs/flutter/setup) untuk menyiapkan CLI jika diperlukan.

### 2. Aktifkan layanan pengiriman

Buka **Project settings → Cloud Messaging** dan pastikan **Firebase Cloud Messaging API (V1)** aktif. Jika belum, buka pengelolaan API yang ditautkan dari halaman tersebut dan aktifkan API untuk proyek yang sama.

### 3. Siapkan kredensial backend

Untuk pengembangan lokal, buka **Project settings → Service accounts → Firebase Admin SDK → Generate new private key**. Buat folder `backend/secrets` jika belum ada, lalu simpan JSON hasil unduhan sebagai `backend/secrets/firebase-service-account.json`. Folder `backend/secrets/` diabaikan Git. Kunci ini hanya dipakai backend dan tidak dikomit atau dimasukkan ke aplikasi Android. `google-services.json` berisi konfigurasi aplikasi, sedangkan JSON service account adalah kredensial server.

Tambahkan konfigurasi berikut pada `backend/.env` yang sudah memuat `DB_*`. Ganti contoh path dengan path absolut di komputer yang menjalankan backend:

```dotenv
FCM_ENABLED=true
GOOGLE_CLOUD_PROJECT=sikos-tb
GOOGLE_APPLICATION_CREDENTIALS="C:/Projects/sikoss/backend/secrets/firebase-service-account.json"
APP_TIME_ZONE=Asia/Jakarta
SIM_POLL_SECONDS=10
```

Firebase Admin memakai Application Default Credentials (ADC). Pada hosting dengan managed service account, gunakan identitas server yang diberi izin mengirim FCM untuk proyek tersebut. Hosting yang menyimpan kredensial sebagai secret environment variable juga dapat memakai `FIREBASE_SERVICE_ACCOUNT_JSON` berisi JSON service account; cukup pilih satu sumber kredensial. Rujukan: [otorisasi pengiriman FCM](https://firebase.google.com/docs/cloud-messaging/auth-server).

### 4. Jalankan migrasi dan backend

Dari folder `backend`, dengan Node.js 24.12.0 atau lebih baru:

```powershell
npm.cmd ci --ignore-scripts
npm.cmd run migrate
npm.cmd start
```

Pastikan migrasi `021`, `060`, `070`, dan `071` sudah tercatat dalam `schema_migrations`. Biarkan proses backend berjalan agar pemeriksaan sewa dan pengiriman antrean tetap aktif.

### 5. Pasang aplikasi dan izinkan notifikasi

Dari folder `mobile`:

```powershell
flutter pub get
flutter run
```

Gunakan Android dengan Google Play services atau emulator Google APIs/Google Play. Untuk HP fisik, jalankan `adb reverse tcp:3000 tcp:3000`, lalu `flutter run --dart-define=API_URL=http://127.0.0.1:3000`. Login sebagai penyewa dan izinkan notifikasi. Registrasi perangkat disimpan melalui `PUT /api/devices/fcm-token`; saat logout, registrasi akun dilepas. Pada Android, force-stop melalui pengaturan sistem mengharuskan aplikasi dibuka lagi sebelum pesan dapat diterima. Lihat [penerimaan pesan Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages).

### 6. Uji aturan pengingat otomatis

Siapkan booking milik akun demo yang berstatus `disetujui`/`selesai`, tanggal akhirnya sudah lewat atau sama dengan hari ini menurut `APP_TIME_ZONE`, dan belum mempunyai baris pada `ulasan`. Setelah perangkat login, minimalkan aplikasi dan tunggu pemeriksaan backend. Notifikasi **Ceritakan pengalamanmu** menyebut nama kos. Ketuk untuk membuka formulir booking tersebut. Kirim ulasan, lalu pastikan job berikutnya tidak membuat pengingat baru untuk booking yang sama.

Periksa status dengan kueri baca berikut pada database tim:

```sql
SELECT n.id,n.user_id,n.entity_id AS booking_id,n.event_key,
  o.status,o.attempts,o.last_error_code
FROM notifications n LEFT JOIN fcm_outbox o ON o.notification_id=n.id
WHERE n.module='reviews' ORDER BY n.id DESC LIMIT 20;
```

`reviews/no-device` berarti antrean menunggu akun mendaftarkan perangkat; `reviews/not-eligible` berarti booking sudah diulas atau kondisi sewanya berubah, sehingga pengiriman dihentikan. Kegagalan sementara pengiriman dicoba ulang dengan jeda yang meningkat, maksimal lima percobaan. Token yang dinyatakan tidak valid dihapus; login atau registrasi berikutnya mendaftarkan token perangkat kembali.

Jika lima percobaan sudah gagal karena kredensial belum dikonfigurasi, perbaiki kredensial lalu antrekan ulang pengingat gagal yang masih perlu dikirim:

```sql
UPDATE fcm_outbox o JOIN notifications n ON n.id=o.notification_id
SET o.status='pending',o.attempts=0,o.next_attempt_at=UTC_TIMESTAMP(3),
  o.processing_started_at=NULL,o.last_error_code=NULL
WHERE n.module='reviews' AND o.status='failed'
  AND o.last_error_code<>'reviews/not-eligible';
```

### 7. Uji pesan langsung dari Firebase Console (opsional)

Untuk memeriksa koneksi FCM, buka halaman **Messaging**, buat pesan notifikasi, lalu gunakan **Send test message** dengan `registration_id` perangkat demo dari tabel `fcm_devices`. Dalam **Custom data**, isi `module=reviews` dan `bookingId=ID_BOOKING_DEMO`. Jika mengisi `notificationId`, nilainya harus menunjuk notifikasi ulasan milik akun demo dengan booking yang sama. Ketuk pesan untuk membuka form atau penjelasan kelayakan booking. Saat aplikasi terbuka, notifikasi Android menyimpan payload booking sehingga pesan Console yang hanya mempunyai dua key tersebut juga dapat dibuka tanpa mencari ID tampilan notifikasi di database.

Setelah memperbarui kode notifikasi Android, hentikan aplikasi lalu jalankan ulang `flutter run`; hot reload tidak memperbarui Kotlin. Hapus notifikasi lama dan kirim pesan baru agar notifikasi membawa payload yang baru. Pengujian harus memakai akun pemilik booking; booking yang sudah diulas atau belum selesai menampilkan penjelasan kelayakan.

Pesan uji ini memeriksa jalur Firebase → HP → halaman ulasan. Pengujian langkah 6 memeriksa aturan otomatis dari data booking. Jadwal pengingat per booking tidak perlu dibuat di Firebase Console. Rujukan: [pengiriman dari Firebase Console](https://firebase.google.com/docs/cloud-messaging/send/firebase-console).

Tes otomatis memakai pengirim Firebase dan perangkat yang disimulasikan. Pengiriman sungguhan harus diuji sesudah kredensial backend, TiDB, izin notifikasi, dan perangkat Android selesai disiapkan.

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
