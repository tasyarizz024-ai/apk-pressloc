# PRESLOC (Presence & Location Tracking)
> **Aplikasi Mobile & Web Presensi & Pemantauan Lokasi Siswa Berbasis Geofencing**  
> *Mata Kuliah: Pemrograman Mobile (Semester 5)*  
> *Platform: Flutter (Android, iOS, Web, Windows)*

---

## 📌 Ringkasan Proyek
Aplikasi **PRESLOC** dikembangkan untuk membantu pihak sekolah, khususnya **Guru Bimbingan Konseling (BK)**, dalam memantau kehadiran dan keberadaan siswa secara real-time selama jam sekolah. Tujuannya adalah mencegah siswa membolos, memantau keselamatan siswa, dan memastikan siswa tetap berada di dalam radius area sekolah yang telah ditentukan.

Aktivasi pelacakan lokasi **hanya bisa dilakukan oleh Guru BK melalui pemindaian QR Code siswa**, demi menjaga privasi dan keamanan data siswa saat di luar jam sekolah.

---

## 👥 Analisis Kebutuhan & Hak Akses (Role-Based Access)

| Role | Hak Akses & Fitur |
|---|---|
| **Siswa** | - Login menggunakan NIS & Kata Sandi.<br>- Menampilkan Dynamic QR Code identitas untuk dipindai Guru BK saat Masuk & Pulang.<br>- Mengirimkan data koordinat GPS ke sistem setelah absensi masuk diaktifkan.<br>- Melihat riwayat presensi mandiri dan status pelacakan diri. |
| **Guru BK** | - Login menggunakan Email & Kata Sandi Guru BK.<br>- Memindai QR Code Siswa untuk mencatat absensi masuk & mengaktifkan tracking lokasi.<br>- Memindai QR Code Siswa untuk mencatat absensi pulang & menonaktifkan tracking lokasi.<br>- Dashboard pemantauan real-time: statistik siswa hadir, izin, di luar area, belum aktif.<br>- Peta digital pemantauan geofencing (radius area sekolah, default 500m).<br>- Daftar log peringatan pelanggaran (siswa keluar radius atau sinyal GPS hilang/tidak terpantau). |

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
               (Android: Background Service | iOS: Foreground)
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
| **1. Role-Based Login** | ✅ **Selesai (Supabase DB)** | Validasi kredensial langsung ke tabel `users` di Supabase (fallback lokal saat offline/testing). Sesi disimpan via `SharedPreferences`. | - |
| **2. Dynamic QR Code Siswa** | ✅ **Selesai** | `qr_flutter` merender QR sungguhan berisi format `PRESLOC|<NIS>|<timestamp>` dengan hitung mundur auto-refresh tiap 3 menit. | - |
| **3. Scan QR Masuk & Pulang** | ✅ **Selesai (Kamera & DB)** | `mobile_scanner` pada Android/iOS di `ScanPage`, deteksi kode `PRESLOC`, switch mode Masuk/Pulang, update tabel `attendance` di Supabase. | - |
| **4. Aktivasi/Nonaktif GPS via QR** | ✅ **Selesai (Realtime Sync)** | Guru BK konfirmasi Masuk -> `attendance.is_tracking_active = true`. HP Siswa secara realtime mendeteksi dan mengaktifkan pengiriman GPS. Mode Pulang menonaktifkan pelacakan. | - |
| **5. Pengiriman Lokasi Siswa** | ✅ **Selesai (Auto Loop)** | Begitu presensi Masuk aktif, HP Siswa mengirim koordinat ke tabel `locations` setiap 15 detik selama aplikasi dibuka. | Lanjutan: Background foreground service untuk Android saat diminimize. |
| **6. Background Tracking (Android/iOS)** | ⚠️ **Sebagian (Foreground Active)** | Pelacakan otomatis aktif selama aplikasi berjalan di layar. | Perlu pustaka `flutter_background_service` untuk tracking saat layar HP mati / diminimize. |
| **7. Peta Real-time Geofencing** | ✅ **Selesai (Live Stream)** | `MapPage` membaca data GPS riil siswa dari tabel `locations` Supabase, menghitung jarak meter ke sekolah (`Geolocator.distanceBetween`), dan menandai status "Aman" / "Di Luar Area". | Lanjutan: Peta interaktif OpenStreetMap (`flutter_map`) / Google Maps. |
| **8. Alur Deteksi Pelanggaran** | ✅ **Selesai (Live Warnings)** | `WarningPage` mendeteksi siswa > 500m dari sekolah ("Di Luar Area") dan deteksi timeout jika koordinat GPS tidak terkirim > 5 menit ("Tidak Terpantau"). | - |

---

## 🔑 Akun Uji Coba (Demo Credentials)

| Role | Identitas (Email / NIS) | Kata Sandi | Halaman yang Dituju |
|---|---|---|---|
| **Siswa** | `0064629105` | `123456` | Beranda Siswa (QR Code & Status Presensi) |
| **Guru BK** | `guru@presloc` | `123456` | Dashboard Guru BK (Scanner, Peta, Daftar Kehadiran, Peringatan) |

---

## 🚀 Panduan Menjalankan Proyek (Flutter & Dart)

### 1. Kesiapan SDK
- **Flutter SDK**: `Flutter 3.47.8` (Dart `3.13.7`)
- **Lokasi Flutter SDK di komputer ini**: `D:\SDK\flutter\bin`
- *(Opsional) Jika command `flutter` belum dikenali di terminal:*
  Tambahkan `D:\SDK\flutter\bin` ke System Environment Variable `PATH`, atau panggil langsung menggunakan path absolut:
  `& "D:\SDK\flutter\bin\flutter.bat" <command>`

### 2. Perintah Menjalankan Aplikasi

#### A. Menjalankan di Web Browser (Chrome / Edge):
```powershell
flutter run -d chrome
# atau
flutter run -d edge
```
*Catatan Web: Fitur kamera hardware scanner dimatikan di browser web demi kompatibilitas (muncul fallback text), namun UI beranda, QR generator, dashboard guru, daftar siswa, dan peta bekerja normal.*

#### B. Menjalankan di Desktop Windows:
```powershell
flutter run -d windows
```

#### C. Menjalankan di Android (Device Fisik / Emulator):
```powershell
flutter devices
flutter run -d <id_perangkat_android>
```
*(Direkomendasikan untuk uji coba kamera pemindai QR dan GPS geofencing asli).*

### 3. Pemeriksaan Kode & Pengujian (Unit & Widget Test)
```powershell
# Analisis kode
flutter analyze

# Jalankan pengujian otomatis
flutter test
```

---

## 📁 Struktur Berkas Penting

```text
apkflutter/
├── lib/
│   └── main.dart            # Seluruh alur utama UI & Mock logic (Login, Siswa, Guru BK, Scanner, Peta)
├── android/                 # Konfigurasi perizinan Android (Camera, Fine/Coarse Location)
├── ios/                     # Konfigurasi perizinan iOS (NSCameraUsageDescription, Location)
├── web/                     # Konfigurasi Flutter Web runner
├── test/
│   ├── widget_test.dart     # Widget testing untuk form login siswa & guru
│   └── screenshots/         # Kumpulan tangkapan layar antarmuka aplikasi
├── pubspec.yaml             # Daftar dependencies pustaka eksternal
├── README.md                # Dokumentasi utama & panduan serah terima proyek kelompok
└── DOKUMENTASI_PROYEK.md    # Detail teknis implementasi & laporan
```

---

## 🛠️ Rekomendasi Langkah Kerja untuk Anggota Kelompok Selanjutnya:
1. **Langkah 1 (Backend & Database Realtime)**: Hubungkan aplikasi ke **Firebase Firestore** atau **Supabase**. Buat tabel `users`, `attendance`, dan `locations` agar HP Guru dan HP Siswa tersinkronisasi online.
2. **Langkah 2 (Push Trigger Presensi Masuk)**: Saat Guru BK klik "Konfirmasi Presensi Masuk", kirim status `is_tracking_active: true` ke dokumen siswa di backend. HP siswa mendengarkan perubahan ini dan otomatis mengaktifkan GPS.
3. **Langkah 3 (Background Location Service)**: Pasang `flutter_background_service` di sisi Siswa agar GPS tetap mengirim koordinat meskipun layar HP mati atau aplikasi dibuka di belakang layar.
4. **Langkah 4 (Peta Interaktif Asli)**: Ganti `CustomPainter` pada `MapPage` dengan library `flutter_map` (OpenStreetMap - gratis tanpa API key) atau `google_maps_flutter` agar titik lokasi siswa tampil akurat di atas peta bumi sungguhan.
