// lib/core/driver_location_pusher.dart
//
// Sumber tunggal posisi real-time armada perangkat Android (shsip Opsi A —
// foreground only). Stream GPS device supir → POST /api/tracking/update-lokasi
// tiap ±5 detik (throttle) selama salah satu layar tugas supir terbuka.
// Backend (updateLokasiTruk) yang kemudian menyebar ke socket
// 'truck_location_update' konsumen (mobile warga + web admin PetaSampah).
//
// Tidak pernah melempar exception keluar; status gagal hanya dilaporkan lewat
// callback onStatus. Tick salanjutnya otomatis mencoba lagi (silent retry).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'constant.dart';

class DriverLocationPusher {
  DriverLocationPusher._();
  static final DriverLocationPusher instance = DriverLocationPusher._();

  /// Interval pengiriman ke backend (sesuai spec: 5 detik).
  static const Duration _sendInterval = Duration(seconds: 5);
  /// Minimal berpindah agar layak dikirim (hemat kuota saat macet/parkir).
  static const double _minMoveMeters = 3.0;

  Timer? _timer;
  StreamSubscription<Position>? _positionStream;
  Position? _latest;
  Position? _lastSent;
  bool _inFlight = false;
  String? _truckId;
  void Function(String pesan)? _onStatus;

  bool get isActive => _timer != null;

  /// Idempotent: kalau sudah aktif, cukup perbarui truckId & callback.
  Future<void> start({
    required String truckId,
    void Function(String pesan)? onStatus,
  }) async {
    _truckId = truckId;
    _onStatus = onStatus;
    if (isActive) {
      debugPrint('[GPS] Pusher sudah aktif, truk di-set ke $truckId');
      return;
    }

    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _onStatus?.call('Izin lokasi tidak aktif, posisi tidak terkirim.');
      return;
    }

    const settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 3,
    );
    _positionStream = Geolocator.getPositionStream(locationSettings: settings)
        .listen((pos) => _latest = pos);

    // Init posisi pertama supaya tick pertama tidak kosong.
    try {
      _latest = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
    } catch (_) {
      // Tick berikutnya akan isi lewat stream.
    }

    _timer = Timer.periodic(_sendInterval, (_) => _flush());
    _flush(); // kirim pertama langsung.
    debugPrint('[GPS] Pusher mulai untuk truk $truckId');
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _positionStream?.cancel();
    _positionStream = null;
    _latest = null;
    _lastSent = null;
    _truckId = null;
    _onStatus = null;
    debugPrint('[GPS] Pusher berhenti');
  }

  void _flush() {
    final pos = _latest;
    final truckId = _truckId;
    if (pos == null || truckId == null || _inFlight) return;

    if (_lastSent != null) {
      final moved = Geolocator.distanceBetween(
        _lastSent!.latitude, _lastSent!.longitude, pos.latitude, pos.longitude,
      );
      if (moved < _minMoveMeters) return;
    }

    _inFlight = true;
    _send(truckId, pos).whenComplete(() => _inFlight = false);
  }

  Future<void> _send(String truckId, Position pos) async {
    try {
      final headers = await ApiClient.authHeaders();
      final res = await http
          .post(
            Uri.parse(ApiConfig.updateLokasiTruk),
            headers: headers,
            body: jsonEncode({
              'truckId': truckId,
              'latitude': pos.latitude,
              'longitude': pos.longitude,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        _lastSent = pos;
        _onStatus?.call('live');
        return;
      }

      // Backend menolak (di luar rute / belum ada rute aktif / dsb).
      try {
        final data = jsonDecode(res.body);
        _onStatus?.call(data['message']?.toString() ?? 'Posisi ditolak server.');
      } catch (_) {
        _onStatus?.call('Posisi ditolak server (HTTP ${res.statusCode}).');
      }
    } catch (_) {
      // Offline / timeout → silent retry, laporkan hanya bila terus gagal
      // (status dikirim supaya UI bisa menandai; tidak perlu snackbar).
      _onStatus?.call('Gagal mengirim posisi — periksa koneksi.');
    }
  }
}
