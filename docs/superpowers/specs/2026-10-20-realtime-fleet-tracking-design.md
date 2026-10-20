# Desain: Real-time Fleet Tracking (Opsi A — Foreground Only)

Tanggal: 2026-10-20
Scope: Mobile-Toba-Bersih (utama), Back-End-Toba-Bersih (tanpa perubahan), Web-Toba-Bersih (tanpa perubahan)

## 1. Tujuan

Posisi armada yang dilihat warga (mobile) dan admin (web PetaSampah) di-update
real-time dari GPS device supir, mengirim posisi berkala setiap 5 detik selama
layar tugas supir terbuka (foreground only).

## 2. Non-goals

- Background tracking / foreground service Android (opsi B — upgrade nanti).
- ETA, optimasi rute, perubahan skema DB, perubahan Web admin.
- Hybrid Google Maps / geofencing otomatis baru.

## 3. Arsitektur (sumber kebenaran tunggal)

```
[Device Supir GPS]
      │ Geolocator.getPositionStream
      ▼
lib/core/driver_location_pusher.dart   (throttle 5 s + gerak ≥3 m)
      │ POST /api/tracking/update-lokasi { truckId, latitude, longitude } + JWT
      ▼
Backend updateLokasiTruk (SUDAH ADA, tanpa perubahan)
      ├─ validasi jarak ke jalur rute ≤100 m (tolak 400 jika di luar)
      ├─ simpan trucks.currentLat/Long + location_history
      ├─ auto-update waypoint ≤50 m → SELESAI / SEDANG_DITUJU
      └─ io.emit('truck_location_update', { truckId, latitude, longitude, timestamp })
               ├──> Web admin PetaSampah.tsx (sudah siap, 0 baris berubah)
               └──> Mobile warga LiveTrackingScreen.dart (sudah siap)
```

Prinsip: device supir = produser posisi tunggal; backend = distributor tunggal;
warga & admin = konsumen pasif. Tidak ada lagi emit socket raw dari supir.

## 4. Komponen Mobile (satu-satunya repo yang diubah)

### 4.1 DriverLocationPusher (baru — `lib/core/driver_location_pusher.dart`)

- API: `start({required String truckId, void Function(String pesan)? onStatus})`,
  `stop()`.
- Stream GPS: `LocationSettings(accuracy: high, distanceFilter: 3)`.
- Aturan kirim:
  - POST maksimal 1× per 5 detik (throttle waktu).
  - Skip jika gerak < 3 m sejak kirim terakhir (macet/parkir diam).
- Request: `ApiClient.authHeaders()` + body JSON + timeout 10 s.
- Error:
  - 400 dari backend (di luar rute / belum ada rute) → lempar pesan via
    `onStatus`, JANGAN crash, JANGAN retry beruntun (tick 5 dtk berikutnya
    naturally retry).
  - Timeout/socket error → silent, set status lokal "gagal kirim".
- `stop()` membatalkan timer kirim, stream GPS, dan flag supaya tidak kirim
  setelah screen dispose.

### 4.2 driver_map_screen.dart

- HAPUS: `_initSocket`, socket field, emit `driver_location_update`,
  hardcoded `driverId: '2'`.
- GANTI: `pusher.start(truckId)` setelah truckId didapat via
  `ApiConfig.truckSaya`, `pusher.stop()` di `dispose`.
- Logika peta/jarak lokal (radius 50 m, saran foto bukti) TIDAK berubah.

### 4.3 daily_route_screen.dart (screen rute harian, sekarang orphan)

- Setelah `_loadRouteData` dapat `_truckId` → `pusher.start(_truckId)`;
  `dispose` → `pusher.stop()`.
- TANGGAL MASUK: `OperatorDashboardTab` sekarang TIDAK PERNAH membuka layar
  ini — wajib dihubungkan (lihat 4.4) supaya seluruh jalur rute
  (`mulai-kerja` → `progress` → telemetry GPS → `selesaikan-waypoint`)
  benar-benar hidup.

### 4.4 operator_dashboard_tab.dart

- Tambah tombol/banner persisten "RUTE HARIAN HARI INI" di area kartu (di atas
  filter) yang `Navigator.push(DailyRouteScreen)`. Tanpa ini, supir tak bisa
  akses rute & tracking mati.
- Kartu tugas `task['latitude'] == null` untuk tipe RUTE → fallback point
  masih boleh, tapi tombol harus tetap aktif.
- (Diluar scope digar disini: `_fetchMyTasks` belum pakai authHeaders.)

### 4.5 live_tracking_screen.dart (warga)

- Listen `truck_location_update` tetap, filter `truckId` tetap.
- Real-time:
  - Animasi marker antar ping (Tween 0→1 sepanjang interval terakhir, ~1 s
    linear) supaya truk tidak teleport tiap 5 dtk.
  - Chip status koneksi socket: "Live", "Menghubungkan…", "Pulihkan koneksi" +
    "posisi terakhir X dtk lalu" dari timestamp event terakhir.
  - Kamera tetap konsentrasi mengikuti marker.

## 5. Backend & Web

- Backend: 0 perubahan (endpoint, emit, riwayat-history per ping sudah oke.
  ~720 baris/truk/jam masih dapat diterima; upgrade filter 30 s jika nanti
  timbul masalah).
- Web: 0 perubahan.

## 6. Kinematika peta warga

- Interpolasi antar 2 titik terakhir menggunakan `LatLngTween` sederhana
  (linear) di `MarkerLayer` child.
- Radius jarak, zoom 16, `userAgentPackageName`: tidak diubah.

## 7. Edge cases

| Situasi | Perilaku |
|---|---|
| Supir di luar koridor rute | Backend 400 → supir dapat status "keluar rute"; tracking ditunda sampai kembali |
| Belum ada rute aktif hari ini | Backend 400 → status "belum ada rute"; tidak crash |
| Supir HP offline | Silent retry tiap tick; status ventilasi kecil di peta supir |
| Truk belum di-assign ke supir | Dialog jelas, pusher tidak start |
| Supir belum tekan Mulai Kerja | Peta warga menampilkan "Truk belum mengirim posisi GPS hari ini" |
| Socket warga lepas | Chip "Menghubungkan…" otomatis coba lagi |

## 8. Verification

- `flutter analyze` 0 error/warning baru.
- Smoke manual dengan backend berjalan:
  1. Login supir (role OPERATOR) → buka Rute Harian → cek backend log
     `[GPS OK]` muncul tiap ~5 s.
  2. Buka PetaSampah web admin → marker truk bergerak real-time.
  3. Buka app warga → Lacak Truk Bertugas → marker bergerak + chip Live.
  4. Jalan keluar jalur → backend tolak → status supir tampil peringatan.
- Regression: tugas ADUAN (DriverMapScreen) tetap bisa diselesaikan dengan
  foto bukti.

## 9. Upgrade nanti (ponytail)

- Opsi B foreground service Android (flutter_foreground_task) jika operator
  perlu memantau saat HP supir dipakai di belakang.
- Filter penulisan location_history tiap 30 s bila tabel membengkak.
