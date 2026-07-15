// lib/core/api_client.dart
//
// Helper kecil untuk menyimpan token JWT hasil login dan melampirkannya
// otomatis sebagai header Authorization di setiap request yang butuh auth
// (mis. endpoint /api/driver/*).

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
}
