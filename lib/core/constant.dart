// lib/core/constant.dart
//
// Konfigurasi terpusat untuk seluruh aplikasi TobaBersih.
// Semua URL API & Socket.IO WAJIB diambil dari sini, JANGAN hardcode
// IP address di masing-masing screen lagi.

class ApiConfig {
  ApiConfig._();

  /// Base URL backend yang sudah di-hosting.
  /// Backend Express berjalan di belakang reverse proxy (Nginx) pada domain
  /// ini, jadi TIDAK perlu menyertakan port (":5000") lagi seperti saat
  /// development lokal.
  static const String baseUrl = 'https://tobabersih.tech';

  /// Prefix untuk semua endpoint REST API.
  static const String apiUrl = '$baseUrl/api';

  /// URL untuk koneksi Socket.IO (real-time tracking, notifikasi, dsb).
  /// Socket.IO di-mount di root server (bukan di bawah /api), jadi
  /// pakai baseUrl langsung.
  static const String socketUrl = baseUrl;

  // ── Auth endpoints ─────────────────────────────────────────────
  static const String login = '$apiUrl/auth/login';
  static const String register = '$apiUrl/auth/register';
  static const String updateProfile = '$apiUrl/auth/update-profile';

  // ── Wilayah ─────────────────────────────────────────────────────
  static const String wilayahPublic = '$apiUrl/wilayah/public';
  static const String checkLocation = '$apiUrl/wilayah/check-location';

  // ── Penugasan (tugas supir) ─────────────────────────────────────
  static const String penugasan = '$apiUrl/penugasan';
  static String penugasanByDriver(String driverId) =>
      '$apiUrl/penugasan?driverId=$driverId';
  static String penugasanStatus(String taskId) =>
      '$apiUrl/penugasan/$taskId/status';
  static String notifikasiUser(String userId) =>
      '$apiUrl/penugasan/notifikasi/user/$userId';

  // ── Driver (dengan token JWT) ────────────────────────────────────
  static const String driverTasksAvailable = '$apiUrl/driver/tasks/available';
  static const String driverStatus = '$apiUrl/driver/status';
  static String driverTasks(String driverId) =>
      '$apiUrl/driver/$driverId/tasks';

  // ── Laporan (aduan masyarakat) ────────────────────────────────────
  static const String laporanCreate = '$apiUrl/laporan/create';
  static String laporanByUser(String userId) => '$apiUrl/laporan/user/$userId';

  // ── Tracking / Rute Harian (dengan token JWT, role OPERATOR) ─────
  static const String truckSaya = '$apiUrl/tracking/truk-saya';
  static const String mulaiKerja = '$apiUrl/tracking/mulai-kerja';
  static const String selesaiKerja = '$apiUrl/tracking/selesai-kerja';
  static const String updateLokasiTruk = '$apiUrl/tracking/update-lokasi';
  static const String selesaikanWaypoint =
      '$apiUrl/tracking/selesaikan-waypoint';
  static String progressWaypoint(String truckId) =>
      '$apiUrl/tracking/progress/$truckId';

  // ── Pelanggan/Warga lihat truk yang bertugas di wilayahnya hari ini ──
  static const String wilayahSaya = '$apiUrl/tracking/wilayah-saya';
}
