// lib/core/api_client.dart
//
// Helper kecil untuk menyimpan token JWT hasil login dan melampirkannya
// otomatis sebagai header Authorization di setiap request yang butuh auth
// (mis. endpoint /api/driver/*).

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ApiClient {
  ApiClient._();

  static const String _tokenKey = 'auth_token';

  /// Panggil ini sekali setelah login berhasil, simpan token dari response.
  static Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  static Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  /// Header standar untuk request JSON. Otomatis menambahkan
  /// `Authorization: Bearer <token>` jika token tersedia.
  static Future<Map<String, String>> authHeaders({
    Map<String, String>? extra,
  }) async {
    final token = await getToken();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (extra != null) ...extra,
    };
  }

  /// Header untuk MultipartRequest (upload foto). Tanpa Content-Type,
  /// karena boundary multipart diisi otomatis oleh package http.
  static Future<Map<String, String>> authHeadersMultipart() async {
    final token = await getToken();
    return {
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// True bila token JWT tidak ada, rusak, atau sudah lewat masa berlakunya.
  /// Dibaca dari klaim `exp` di payload JWT (tanpa verifikasi tanda tangan —
  /// verifikasi tetap dilakukan server; ini hanya supaya aplikasi tahu kapan
  /// harus meminta login ulang).
  static Future<bool> isTokenExpired() async {
    final token = await getToken();
    if (token == null || token.isEmpty) return true;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final exp = payload['exp'];
      if (exp is! num) return false; // token tanpa exp: anggap masih berlaku
      final expiry = DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000);
      // Beri jeda 1 menit agar tidak kedaluwarsa di tengah request.
      return DateTime.now().isAfter(expiry.subtract(const Duration(minutes: 1)));
    } catch (_) {
      return true;
    }
  }

  /// Bersihkan sesi login tanpa menghapus penanda onboarding
  /// (`isFirstTime`), supaya onboarding tidak muncul lagi setelah logout.
  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    final bool? isFirstTime = prefs.getBool('isFirstTime');
    await prefs.clear();
    if (isFirstTime != null) {
      await prefs.setBool('isFirstTime', isFirstTime);
    }
  }
}
