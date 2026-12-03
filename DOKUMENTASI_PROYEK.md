# Dokumentasi Proyek PRESLOC (Presence & Location Tracking)
> **Aplikasi Mobile Presensi & Pemantauan Lokasi Siswa Berbasis Geofencing**  
> *Mata Kuliah: Pemrograman Mobile (Semester 5)*  
> *Target Platform: Android & iOS (Flutter)*

---

## 1. Ringkasan & Ruang Lingkup Proyek

Aplikasi **PRESLOC** dibuat untuk membantu pihak sekolah, khususnya **Guru Bimbingan Konseling (BK)**, dalam memantau kehadiran dan keberadaan siswa selama jam sekolah berlangsung demi menjaga kedisiplinan dan keamanan siswa.

### Pembagian Hak Akses (Role-Based Access):
1. **Siswa**:
   - Menampilkan QR Code berisi token acak dari server, bukan NIS langsung.
   - Mengizinkan pelacakan GPS saat jam sekolah setelah dipindai oleh Guru BK.
   - Melihat status presensi masuk/pulang serta status pelacakan diri.
2. **Guru BK**:
   - Memindai (scan) QR Code siswa untuk presensi masuk sekaligus mengaktifkan pelacakan GPS.
   - Memantau sebaran lokasi siswa secara real-time pada peta digital.
   - Menerima notifikasi otomatis (geofencing) jika siswa berada di luar radius area sekolah atau tidak mengirim pembaruan lokasi.
   - Memindai kembali QR Code siswa saat jam kepulangan untuk menutup presensi dan mematikan pelacakan GPS.
   - Peringatan radius dan jumlah siswa di luar area hanya berlaku untuk siswa yang belum tercatat pulang pada hari tersebut.

Pada navigasi bawah Guru BK, label menu hanya ditampilkan pada tab yang sedang dipilih agar tujuh menu tetap lebih ringkas di layar ponsel. Navigasi siswa tetap menampilkan seluruh label.

Presensi Masuk memerlukan lokasi terakhir yang diterima server berumur maksimal 60 detik dan berada dalam radius sekolah. Saat QR dibuat/diperbarui, aplikasi mengirim satu snapshot lokasi; tracking berkala baru aktif setelah presensi Masuk. Server menghitung jarak dari koordinat, bukan dari jarak/status klien. QR diterbitkan sebagai token acak oleh server, berlaku 3 menit, dan hanya dapat dipakai sekali. Jika snapshot lokasi lebih lama dari 60 detik, siswa perlu memperbarui QR sebelum presensi Masuk. Presensi Pulang memerlukan presensi Masuk pada tanggal yang sama. Aturan ini memerlukan migrasi [`supabase/presloc_attendance_security.sql`](./supabase/presloc_attendance_security.sql) dijalankan pada project Supabase setelah RPC dasar. Umur lokasi tidak mencegah GPS spoofing pada perangkat yang dikompromikan.

---

## 2. Alur Sistem Aplikasi (System Flow)

```
[ Siswa Tiba di Sekolah ] 
            │
            ▼
[ Buka QR Code di Aplikasi Siswa ] ────► [ Guru BK Pindai QR dengan Kamera ]
                                                         │
                                                         ▼
                                          [ Tercatat Presensi Masuk ]
                                                         │
                                                         ▼
                                          [ Sistem Mengaktifkan GPS Tracking ]
                                                         │
                                                         ▼
                                          [ Pemantauan Real-time di Peta Guru BK ]
                                                         │
            ┌────────────────────────────────────────────┴────────────────────────────────────────────┐
            ▼                                                                                         ▼
  [ Siswa di Dalam Radius ]                                                  [ Siswa Keluar Radius / GPS Nonaktif ]
            │                                                                                         │
     (Status: AMAN)                                                               (Status: "Di Luar Area" / "Tidak Terpantau")
            │                                                                                         │
            │                                                                           [ Muncul Notifikasi di Menu Warning ]
            │                                                                                         │
            └────────────────────────────────────────────┬────────────────────────────────────────────┘
                                                         │
                                                         ▼
                                         [ Jam Kepulangan Sekolah ]
                                                         │
                                                         ▼
                                  [ Guru BK Pindai QR Pulang Siswa ]
                                                         │
                                                         ▼
                                  [ Tercatat Kepulangan & GPS Tracking Dimatikan ]
```

---

## 3. Akun Uji Coba (Credentials Testing)

| Role | Identitas (Email / NIS) | Kata Sandi | Halaman Awal |
|---|---|---|---|
| **Siswa** | `0064629105` | `123456` | Beranda Siswa & QR Code |
| **Guru BK** | `guru@presloc` | `123456` | Dashboard Guru BK, Scanner, & Peta |

---

## 4. Status Implementasi Fitur Saat Ini

-  **Autentikasi & Form Login**: Validasi input NIS / Email dan kata sandi dengan feedback visual SnackBar.
-  **Session Persistence**: Penyimpanan sesi login menggunakan `shared_preferences` (auto-login saat aplikasi ditutup/buka kembali).
-  **Logout**: Tombol logout pada profil yang menghapus data sesi.
-  **Dynamic QR Code Siswa**: QR berisi token acak server, berlaku 3 menit, dan hanya dapat dipakai sekali saat presensi.
-  **Kamera QR Scanner Guru BK**: Integrasi kamera langsung via `mobile_scanner` dengan tombol flash dan switch camera.
-  **GPS & Geofencing Calculation**: Pengambilan koordinat posisi real-time via `geolocator` dan perhitungan jarak (meter) ke koordinat sekolah (`-7.797068, 110.370529`).
-  **Modal Detail Pelanggaran**: Bottom Sheet rincian pelanggaran pada halaman peringatan Guru BK.
-  **Izin Perangkat (Permissions)**: Konfigurasi perizinan `CAMERA` dan `ACCESS_FINE_LOCATION` di Android (`AndroidManifest.xml`) dan iOS (`Info.plist`).

---

## 5. Rencana & Backlog Pengembangan Selanjutnya

1. **Background Service**: Menjalankan pengiriman koordinat GPS siswa saat aplikasi diminimize (misal menggunakan library `flutter_background_service`).
2. **Cloud Database / Realtime Backend**: Sinkronisasi data presensi dan koordinat secara live antar perangkat (misal menggunakan Firebase / Supabase).
3. **Peta Marker Interaktif**: Menampilkan visual marker siswa langsung di atas peta (menggunakan `google_maps_flutter` atau `flutter_map`).
4. **Push Notification Alert**: Mengirimkan notifikasi push instan ke perangkat Guru BK saat status geofencing siswa terpicu "Di Luar Area".

---

## 6. Berkas Terkait di Repository Ini

- [Laporan_Progres_Mingguan.docx](file:///d:/Tugas%20Kuliah/SEM%205/Pemrograman%20Mobile/Project_school/apkflutter/Laporan_Progres_Mingguan.docx) : Berkas laporan mingguan lengkap dengan tangkapan layar (screenshot) untuk dikumpulkan.
- [lib/main.dart](file:///d:/Tugas%20Kuliah/SEM%205/Pemrograman%20Mobile/Project_school/apkflutter/lib/main.dart) : Source code utama aplikasi PRESLOC.
- `test/screenshots/` : Folder kumpulan screenshot layar aplikasi yang diekstrak.
