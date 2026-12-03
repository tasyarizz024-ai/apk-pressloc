# PRESLOC (Presence & Location Tracking)
> **Aplikasi Mobile & Web Presensi & Pemantauan Lokasi Siswa Berbasis Geofencing**  
> *Mata Kuliah: Pemrograman Mobile (Semester 5)*  
> *Platform: Flutter (Android, iOS, Web, Windows)*

---

## 📌 Ringkasan Proyek
Aplikasi **PRESLOC** dikembangkan untuk membantu pihak sekolah, khususnya **Guru Bimbingan Konseling (BK)**, memantau kehadiran dan lokasi siswa selama jam sekolah. Data pemantauan disegarkan secara berkala melalui Supabase; frekuensi pembaruan bergantung pada koneksi jaringan dan aplikasi yang tetap berjalan.

Aktivasi pelacakan lokasi **hanya bisa dilakukan oleh Guru BK melalui pemindaian QR Code siswa**, demi menjaga privasi dan keamanan data siswa saat di luar jam sekolah.

---

## 👥 Analisis Kebutuhan & Hak Akses (Role-Based Access)

| Role | Hak Akses & Fitur |
|---|---|
| **Siswa** | - Login menggunakan NIS & kata sandi melalui satu tombol login.<br>- Menampilkan QR identitas untuk dipindai Guru BK saat Masuk & Pulang.<br>- Mengirimkan koordinat GPS setelah absensi masuk diaktifkan.<br>- Melihat status pelacakan dan riwayat presensi milik akun sendiri; tidak dapat membuka peta atau presensi siswa lain. |
| **Guru BK** | - Login menggunakan email & kata sandi; peran dibaca otomatis dari akun.<br>- Memindai QR siswa untuk mencatat Masuk/Pulang dan mengatur tracking lokasi.<br>- Dashboard, daftar presensi, peta, dan peringatan menggunakan data Supabase; halaman menampilkan keadaan kosong atau error bila data belum tersedia.<br>- Mengatur nama sekolah, koordinat, dan radius aman melalui peta.<br>- Mengubah kata sandi dan foto profil melalui tab Profil.<br>- Melihat serta mengunduh rekap presensi per kelas dan semester dalam format Excel. |

Ilustrasi dan logo pada halaman login menggunakan aset dari folder `design-ui`. Tombol login tunggal menentukan peran dari akun yang cocok di tabel `users`; aplikasi tidak menyediakan akun demo atau fallback login offline. Nama sekolah, koordinat, dan radius tersinkron melalui baris `id = 1` pada tabel Supabase `school_settings`. Nama dan foto profil disimpan untuk akun pengguna dan diperbarui pada tampilan aplikasi yang relevan.

**Konfigurasi Supabase wajib dilakukan sebelum menjalankan aplikasi.** Pastikan tabel `users`, `attendance`, `locations`, dan `school_settings` beserta RPC login, pengaturan sekolah, profil, dan akses presensi telah disiapkan sesuai skema yang digunakan aplikasi. RPC akses data harus memverifikasi kredensial dan hanya mengembalikan data yang diperlukan. Jangan memberi `GRANT SELECT` publik pada tabel `users`, `attendance`, atau `locations`. Jangan menaruh service-role key di aplikasi. Pengaturan `school_settings` menggunakan Realtime; data lain diperbarui berkala. Kata sandi sesi hanya tersimpan di memori aplikasi, sehingga pengguna harus login lagi setelah aplikasi ditutup.

### Menyiapkan backend untuk hasil clone

Repo ini menggunakan project Supabase yang dikonfigurasi di `lib/main.dart` melalui URL dan publishable key. Key tersebut memang digunakan oleh aplikasi klien; jangan menggantinya dengan service-role key. Jika memakai project Supabase yang sama, pastikan akun dan skema backend project itu masih tersedia.

File [`supabase/presloc_access_rpcs.sql`](./supabase/presloc_access_rpcs.sql) berisi RPC tambahan untuk data/aksi Guru BK, data/lokasi siswa, dan perubahan nama Guru BK. Jalankan di Supabase SQL Editor hanya jika RPC tersebut belum diterapkan. File ini **bukan migrasi database lengkap**: ia mengasumsikan tabel dan kolom yang digunakan aplikasi sudah ada, serta tidak membuat semua RPC dasar seperti login, pembaruan profil, dan pengaturan sekolah. Untuk project Supabase baru, siapkan skema dan seluruh RPC sesuai kontrak aplikasi terlebih dahulu. Jangan gunakan konfigurasi autentikasi saat ini untuk data siswa produksi tanpa penguatan keamanan.

### Penguatan validasi presensi

Setelah RPC akses dasar di atas tersedia, jalankan [`supabase/presloc_attendance_security.sql`](./supabase/presloc_attendance_security.sql) sekali melalui Supabase SQL Editor. Migrasi ini mengganti RPC presensi/lokasi dan menambahkan tabel privat token QR. Jangan menjalankannya sebelum helper `presloc_require_guru` dan `presloc_require_student` tersedia.

Presensi **Masuk** kini memerlukan lokasi terakhir yang diterima server berumur maksimal 60 detik dan berada dalam radius `school_settings`; server menghitung jarak dari koordinat, bukan dari jarak/status yang dikirim aplikasi. Saat QR dibuat/diperbarui, aplikasi mengirim satu snapshot lokasi sebelum presensi (bukan tracking berkala); jika lokasi sudah lebih dari 60 detik, Guru BK perlu meminta siswa memperbarui QR sebelum mencoba lagi. Presensi **Pulang** memerlukan presensi Masuk hari ini. QR baru diterbitkan server, berlaku 3 menit, dan hanya dapat dipakai sekali untuk presensi. Tanggal serta waktu presensi ditetapkan server menggunakan zona waktu `Asia/Jakarta`.

Validasi umur lokasi bukan bukti anti-pemalsuan GPS: koordinat tetap berasal dari perangkat siswa dan bisa dimanipulasi pada perangkat yang dikompromikan. Uji migrasi dengan akun uji dan perangkat nyata sebelum digunakan; siapkan akses Guru BK untuk membantu bila GPS/koneksi siswa tidak tersedia.

---

## 🔄 Perancangan Alur Sistem (System Flow)

```
                       [ Siswa Datang ke Sekolah ]
                                    │
                                    ▼
                     [ Buka QR Code di HP Siswa ]
                                    │
                                    ▼
                  [ Guru BK Memindai QR Code Siswa ]
                                    │
                                    ▼
                [ Presensi Masuk Tercatat di Sistem ]
                                    │
                                    ▼
                 [ GPS Tracking Siswa Mulai DIAKTIFKAN ]
               (selama aplikasi siswa aktif/terbuka)
                                    │
                                    ▼
               [ Guru BK Memantau Posisi Siswa via Peta Digital ]
                                    │
        ┌───────────────────────────┴───────────────────────────┐
        ▼                                                       ▼
 [ Di Dalam Radius Area ]                               [ Di Luar Radius / GPS Mati ]
  Status: "Aman / Hadir"                                 Status: "Di Luar Area" / "Tidak Terpantau"
        │                                                       │
        │                                               [ Notifikasi Peringatan ke Guru BK ]
        │                                                       │
        └───────────────────────────┬───────────────────────────┘
                                    │
                                    ▼
                         [ Jam Kepulangan Sekolah ]
                                    │
                                    ▼
                  [ Guru BK Memindai QR Pulang Siswa ]
                                    │
                                    ▼
             [ Presensi Pulang Tercatat & GPS Tracking DIMATIKAN ]
```

---

## 📊 Matriks Progres Proyek: Apa yang Sudah Ada vs Apa yang Kurang

| Kebutuhan Rencana | Status Saat Ini | Detail Implementasi Codebase | Kekurangan / Backlog Selanjutnya |
|---|---|---|---|
| **1. Role-Based Login** | ✅ **Selesai (Supabase DB)** | Satu tombol login memeriksa kredensial melalui RPC `login_presloc` dan membuka halaman sesuai peran akun. Kata sandi sesi hanya tersimpan di memori selama aplikasi berjalan; tidak ada fallback akun demo. | - |
| **2. Dynamic QR Code Siswa** | ✅ **Selesai** | `qr_flutter` merender token acak dari server; token berlaku 3 menit, dirotasi berkala, dan divalidasi sekali pakai saat presensi. | Memerlukan migrasi `supabase/presloc_attendance_security.sql` pada backend. |
| **3. Scan QR Masuk & Pulang** | ✅ **Selesai (Kamera & DB)** | `mobile_scanner` tersedia di Android/iOS pada `ScanPage`, mendeteksi kode `PRESLOC` dan menggunakan RPC untuk mencatat tabel `attendance`. | Pemindaian kamera tidak tersedia di browser desktop. |
| **4. Aktivasi/Nonaktif GPS via QR** | ✅ **Selesai (Pengecekan Berkala)** | Guru BK konfirmasi Masuk -> `attendance.is_tracking_active = true`. HP siswa memeriksa status presensi secara berkala dan mengaktifkan pengiriman GPS. Mode Pulang menonaktifkan pelacakan. | - |
| **5. Pengiriman Lokasi Siswa** | ✅ **Selesai (Auto Loop)** | Begitu presensi Masuk aktif, HP Siswa mengirim koordinat ke tabel `locations` setiap 15 detik selama aplikasi dibuka. | Lanjutan: Background foreground service untuk Android saat diminimize. |
| **6. Background Tracking (Android/iOS)** | ⚠️ **Sebagian (Foreground Active)** | Pelacakan otomatis aktif selama aplikasi berjalan di layar. | Perlu pustaka `flutter_background_service` untuk tracking saat layar HP mati / diminimize. |
| **7. Peta Geofencing** | ✅ **Selesai (Pengecekan Berkala)** | `MapPage` membaca data GPS siswa melalui RPC, menghitung jarak meter ke sekolah (`Geolocator.distanceBetween`), dan menandai status "Aman" / "Di Luar Area". | Pembaruan bergantung pada koneksi dan pengiriman lokasi dari perangkat siswa. |
| **8. Alur Deteksi Pelanggaran** | ✅ **Selesai (Pengecekan Berkala)** | `WarningPage` mendeteksi siswa di luar radius sekolah yang dikonfigurasi dan lokasi yang tidak diperbarui lebih dari 5 menit. | Bukan sistem notifikasi push server-side; aplikasi Guru BK harus berjalan untuk memeriksa dan menampilkan peringatan. |

---

## 🔑 Akun

Aplikasi tidak menyertakan akun demo. Tambahkan akun Guru BK melalui prosedur administrasi Supabase yang aman. Akun siswa dapat ditambahkan melalui menu **Siswa → Import Excel** dengan kolom `Nama`, `NIS`, `Kelas` pada baris pertama; akun baru menggunakan kata sandi awal `123456` dan diminta menggantinya saat login pertama. Jangan memasukkan data pribadi nyata ke berkas contoh atau repositori.

---

## ⚠️ Kesiapan dan Batasan Penggunaan

Aplikasi dapat dijalankan untuk demonstrasi dan uji coba terbatas setelah Supabase dikonfigurasi. **Belum direkomendasikan untuk penggunaan produksi dengan data siswa sungguhan** tanpa penguatan keamanan dan pengujian operasional lebih lanjut:

- Mekanisme login aplikasi saat ini memeriksa kredensial melalui RPC dan belum memakai Supabase Auth. Migrasikan autentikasi ke Supabase Auth serta tegakkan RLS berdasarkan sesi pengguna sebelum penggunaan produksi.
- Jangan menyimpan kata sandi dalam bentuk teks biasa. Migrasikan akun dan mekanisme perubahan kata sandi ke penyimpanan autentikasi yang aman.
- Lokasi GPS berasal dari perangkat siswa dan tidak dapat dianggap tahan manipulasi. Evaluasi kebijakan, persetujuan, retensi, serta akses ke data lokasi siswa.
- Pelacakan lokasi berjalan saat aplikasi siswa aktif/terbuka; background tracking saat aplikasi diminimalkan belum dijamin.
- Peringatan diproses oleh aplikasi Guru BK yang berjalan, bukan push notification server yang dijamin terkirim.
- Uji izin kamera/lokasi, jaringan buruk/terputus, presensi masuk-pulang, pembaruan geofence, impor siswa, rekap, serta pemulihan akun pada perangkat nyata sebelum digunakan.
- APK release saat ini perlu konfigurasi signing key milik pemilik aplikasi sebelum distribusi resmi. Jangan membagikan APK yang ditandatangani dengan debug key sebagai rilis produksi.

### Uji dengan laptop dan HP

Laptop dapat menjalankan versi web sementara HP Android menjalankan APK, dan keduanya mengakses Supabase yang sama:

```powershell
# Laptop: jalankan web di Edge
flutter run -d edge

# HP Android tersambung USB dengan USB debugging aktif
flutter devices
flutter run -d <id_perangkat_android>
```

Gunakan akun Guru BK di satu perangkat dan akun siswa di perangkat lain. Browser desktop tidak mendukung pemindaian QR pada aplikasi ini, jadi pengujian alur scan kamera yang sesungguhnya memerlukan HP dengan kamera untuk akun Guru BK dan perangkat siswa yang menampilkan QR. Laptop dapat dipakai sebagai perangkat tambahan untuk memantau dashboard, tetapi bukan pengganti pengujian GPS pada HP.

---

## 🚀 Panduan Menjalankan Proyek (Flutter & Dart)

### 1. Kesiapan SDK
- Pasang Flutter SDK dan pastikan `flutter doctor -v` menunjukkan kebutuhan platform yang akan dipakai tersedia.
- Jika PowerShell tidak mengenali `flutter`, tambahkan folder `bin` Flutter SDK ke `PATH`, atau panggil `flutter.bat` memakai path lengkap:
  ```powershell
  & "D:\SDK\flutter\bin\flutter.bat" doctor -v
  ```
- **Android Studio tidak wajib.** Untuk membangun APK, pasang Android SDK Command-line Tools untuk Windows dari [halaman unduhan Android Studio](https://developer.android.com/studio#command-line-tools-only). Ekstrak isi paket sehingga `sdkmanager.bat` berada di `D:\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat`.
- `sdkmanager` membutuhkan Java/JDK yang sesuai dengan versi Android Gradle Plugin proyek. Pastikan `java -version` berhasil sebelum menginstal paket Android.
- Konfigurasikan Flutter dan terima lisensi Android:
  ```powershell
  $Sdk = "D:\Android\Sdk"
  & "D:\SDK\flutter\bin\flutter.bat" config --android-sdk $Sdk
  & "$Sdk\cmdline-tools\latest\bin\sdkmanager.bat" "--sdk_root=$Sdk" --licenses
  ```
  Ketik `y` untuk lisensi yang diminta. Instal NDK yang diminta oleh proyek (saat ini `28.2.13676358`) melalui SDK Manager:
  ```powershell
  & "$Sdk\cmdline-tools\latest\bin\sdkmanager.bat" "--sdk_root=$Sdk" "platform-tools" "ndk;28.2.13676358"
  ```
- Pada `android/local.properties` lokal (jangan commit file ini), pastikan `sdk.dir` menunjuk ke lokasi SDK yang benar, misalnya `sdk.dir=D:\\Android\\Sdk`. Folder SDK/NDK dapat ditempatkan di drive lain yang memiliki ruang cukup.
- Jika build gagal karena folder NDK tidak lengkap atau `source.properties` hilang, hapus hanya direktori versi NDK yang disebutkan pada pesan error, lalu pasang ulang versi tersebut melalui `sdkmanager`.

### 2. Perintah Menjalankan Aplikasi

Ambil dependency setelah clone atau saat `pubspec.yaml` berubah:
```powershell
& "D:\SDK\flutter\bin\flutter.bat" pub get
```

#### A. Menjalankan di Web Browser (Chrome / Edge):
```powershell
& "D:\SDK\flutter\bin\flutter.bat" run -d edge
```
*Catatan Web: Pemindai kamera tersedia di Android/iOS. Pada browser desktop, aplikasi menampilkan pemberitahuan bahwa scanner memerlukan perangkat mobile; tidak ada scan simulasi.*

#### B. Menjalankan di Desktop Windows:
```powershell
& "D:\SDK\flutter\bin\flutter.bat" run -d windows
```

#### C. Menjalankan di Android (Device Fisik / Emulator):
```powershell
& "D:\SDK\flutter\bin\flutter.bat" devices
& "D:\SDK\flutter\bin\flutter.bat" run -d <id_perangkat_android>
```
*(Direkomendasikan untuk uji coba kamera pemindai QR dan GPS geofencing asli).*

#### D. Membuat APK
```powershell
& "D:\SDK\flutter\bin\flutter.bat" build apk --release
```
Hasil build berada di `build\app\outputs\flutter-apk\app-release.apk`. Konfigurasi Android saat ini menggunakan debug signing; jangan distribusikan hasil tersebut sebagai rilis produksi. Buat dan konfigurasi signing key privat sebelum rilis resmi, dan simpan key serta kata sandinya di luar repositori.

### 3. Pemeriksaan Kode & Pengujian (Unit & Widget Test)
```powershell
# Analisis kode
& "D:\SDK\flutter\bin\flutter.bat" analyze

# Jalankan pengujian otomatis
& "D:\SDK\flutter\bin\flutter.bat" test
```

---

## 📁 Struktur Berkas Penting

```text
apkflutter/
├── lib/
│   └── main.dart            # Alur UI, login, siswa, Guru BK, scanner, dan peta
├── android/                 # Konfigurasi perizinan Android (Camera, Fine/Coarse Location)
├── ios/                     # Konfigurasi perizinan iOS (NSCameraUsageDescription, Location)
├── web/                     # Konfigurasi Flutter Web runner
├── test/
│   └── widget_test.dart     # Widget tests untuk alur dan tampilan aplikasi
├── design-ui/               # Aset visual UI
├── pubspec.yaml             # Daftar dependencies pustaka eksternal
├── README.md                # Dokumentasi utama & panduan serah terima proyek kelompok
└── DOKUMENTASI_PROYEK.md    # Detail teknis implementasi & laporan
```
