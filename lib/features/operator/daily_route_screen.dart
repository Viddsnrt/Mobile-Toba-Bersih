// lib/features/operator/daily_route_screen.dart
//
// Layar "Tugas Harian" — rute rutin per truk per hari (RouteTemplate +
// RouteWaypoint di backend), TERPISAH dari tugas ADUAN.
//
// Cara kerja (SESUAI PERMINTAAN): karena aplikasi ini TIDAK memakai Google
// Maps / background live-tracking service, penyelesaian titik TIDAK otomatis
// dari pergerakan GPS. Alurnya manual & berurutan, sama seperti tugas ADUAN:
//   1. Supir buka layar ini -> backend kasih tahu titik mana yang jadi
//      target sekarang ("SEDANG_DITUJU").
//   2. Supir berkendara ke titik itu. Saat sudah berada dalam radius
//      (<= 50 meter), tombol "Selesaikan Titik Ini" aktif.
//   3. Klik tombol -> titik itu ditandai SELESAI, titik berikutnya otomatis
//      jadi target baru.
//   4. Ulangi sampai titik terakhir. Baru setelah titik TERAKHIR selesai,
//      tombol "Selesaikan Rute Hari Ini" (menutup keseluruhan hari kerja)
//      aktif.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:toba_bersih/core/constant.dart';
import 'package:toba_bersih/core/api_client.dart';
import 'package:toba_bersih/core/driver_location_pusher.dart';

class DailyRouteScreen extends StatefulWidget {
  const DailyRouteScreen({super.key});

  @override
  State<DailyRouteScreen> createState() => _DailyRouteScreenState();
}

class _DailyRouteScreenState extends State<DailyRouteScreen> {
  final MapController _mapController = MapController();
  final double _allowedRadiusInMeters = 50.0;

  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  String? _truckId;
  String _plateNumber = '';

  // Setiap item: { id, order, nama, status, lat, lng }
  List<Map<String, dynamic>> _waypoints = [];

  LatLng? _currentPos;
  StreamSubscription<Position>? _positionStream;

  // Status telemetry GPS (DriverLocationPusher): 'live' = terkirim, selain
  // itu = pesan peringatan (circulasi di panel, bukan snackbar spam).
  String? _pusherStatus;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    unawaited(DriverLocationPusher.instance.stop());
    super.dispose();
  }

  Map<String, dynamic>? get _currentTarget {
    try {
      return _waypoints.firstWhere((wp) => wp['status'] == 'SEDANG_DITUJU');
    } catch (_) {
      return null;
    }
  }

  bool get _isRouteComplete =>
      _waypoints.isNotEmpty && _waypoints.every((wp) => wp['status'] == 'SELESAI');

  double? get _distanceToTarget {
    final target = _currentTarget;
    if (target == null || _currentPos == null) return null;
    return Geolocator.distanceBetween(
      _currentPos!.latitude,
      _currentPos!.longitude,
      (target['lat'] as num).toDouble(),
      (target['lng'] as num).toDouble(),
    );
  }

  bool get _isWithinRadius {
    final d = _distanceToTarget;
    return d != null && d <= _allowedRadiusInMeters;
  }

  Future<void> _init() async {
    await _startLocationTracking();
    await _loadRouteData();
  }

  Future<void> _startLocationTracking() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Izin lokasi diperlukan untuk memakai rute harian.';
        });
      }
      return;
    }

    try {
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      if (mounted) {
        setState(() => _currentPos = LatLng(pos.latitude, pos.longitude));
      }
    } catch (_) {}

    const settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    );
    _positionStream =
        Geolocator.getPositionStream(locationSettings: settings).listen(
      (pos) {
        if (!mounted) return;
        setState(() => _currentPos = LatLng(pos.latitude, pos.longitude));
      },
    );
  }

  /// True bila ada titik yang dicapai (arrivedAt) pada tanggal hari ini,
  /// menurut jam HP. Dipakai untuk mendeteksi pekerjaan yang sudah berjalan.
  bool _adaTitikDicapaiHariIni(dynamic waypoints) {
    if (waypoints is! List) return false;
    final now = DateTime.now();
    for (final wp in waypoints) {
      final raw = wp is Map ? wp['arrivedAt'] : null;
      if (raw is! String) continue;
      final t = DateTime.tryParse(raw)?.toLocal();
      if (t != null &&
          t.year == now.year &&
          t.month == now.month &&
          t.day == now.day) {
        return true;
      }
    }
    return false;
  }

  Future<void> _loadRouteData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final headers = await ApiClient.authHeaders();

      // 1) Cari truckId milik supir yang login
      final truckRes =
          await http.get(Uri.parse(ApiConfig.truckSaya), headers: headers);
      final truckData = jsonDecode(truckRes.body);

      // Token kedaluwarsa / tidak valid: server membalas 401/403 dengan field
      // `error` (bukan `message`), jadi beri pesan yang jelas ke supir.
      if (truckRes.statusCode == 401 || truckRes.statusCode == 403) {
        setState(() {
          _isLoading = false;
          _errorMessage =
              'Sesi login Anda sudah berakhir. Silakan keluar dari aplikasi lalu masuk kembali.';
        });
        return;
      }

      if (truckRes.statusCode != 200 || truckData['success'] != true) {
        setState(() {
          _isLoading = false;
          _errorMessage =
              truckData['message'] ?? 'Anda belum terhubung ke truk manapun.';
        });
        return;
      }

      _truckId = truckData['data']['id'].toString();
      _plateNumber = truckData['data']['plateNumber'] ?? '-';

      // 2) Ambil progress waypoint hari ini DULU, sebelum "mulai kerja".
      //    Endpoint mulai-kerja di backend me-reset SEMUA titik ke
      //    BELUM_DILALUI bila status truk AVAILABLE. Status truk bisa berubah
      //    jadi AVAILABLE di tengah shift (mis. auto-koreksi saat admin membuka
      //    halaman Data Armada), sehingga memanggil mulai-kerja setiap kali
      //    layar ini dibuka bisa menghapus progres supir hari ini.
      var progressRes = await http.get(
        Uri.parse(ApiConfig.progressWaypoint(_truckId!)),
        headers: headers,
      );
      var progressData = jsonDecode(progressRes.body);

      // 3) Panggil mulai-kerja HANYA bila pekerjaan hari ini belum dimulai:
      //    truk belum BUSY dan belum ada titik yang dicapai hari ini.
      if (progressRes.statusCode == 200 && progressData['success'] == true) {
        final bool sudahMulaiHariIni =
            progressData['data']?['statusTruk'] == 'BUSY' ||
                _adaTitikDicapaiHariIni(progressData['data']?['waypoints']);

        if (!sudahMulaiHariIni) {
          await http.post(
            Uri.parse(ApiConfig.mulaiKerja),
            headers: headers,
            body: jsonEncode({'truckId': _truckId}),
          );
          // Ambil ulang progress setelah reset titik oleh mulai-kerja.
          progressRes = await http.get(
            Uri.parse(ApiConfig.progressWaypoint(_truckId!)),
            headers: headers,
          );
          progressData = jsonDecode(progressRes.body);
        }
      }

      // 3b) Aktifkan telemetry GPS real-time (throttle 5 dtk di pusher).
      DriverLocationPusher.instance.start(
        truckId: _truckId!,
        onStatus: (status) {
          if (!mounted || status == _pusherStatus) return;
          setState(() => _pusherStatus = status);
        },
      );

      if (progressRes.statusCode != 200 || progressData['success'] != true) {
        setState(() {
          _isLoading = false;
          _errorMessage = progressData['message'] ??
              'Belum ada rute harian yang dijadwalkan untuk Anda hari ini.';
        });
        return;
      }

      final List<dynamic> wpRaw = progressData['data']['waypoints'] ?? [];
      final waypoints = wpRaw
          .map((wp) => {
                'id': wp['id'].toString(),
                'order': wp['order'],
                'nama': wp['nama'],
                'status': wp['status'],
                'lat': wp['lat'],
                'lng': wp['lng'],
              })
          .toList();
      waypoints.sort((a, b) => (a['order'] as num).compareTo(b['order'] as num));

      setState(() {
        _waypoints = waypoints;
        _isLoading = false;
      });

      // Pusatkan peta ke rute
      if (_waypoints.isNotEmpty) {
        final first = _waypoints.first;
        _mapController.move(
          LatLng((first['lat'] as num).toDouble(), (first['lng'] as num).toDouble()),
          14.0,
        );
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Gagal memuat data rute. Periksa koneksi internet Anda.';
      });
    }
  }

  Future<void> _selesaikanTitikIni() async {
    final target = _currentTarget;
    if (target == null || _currentPos == null || _truckId == null) return;

    setState(() => _isSubmitting = true);
    try {
      final headers = await ApiClient.authHeaders();
      final res = await http.post(
        Uri.parse(ApiConfig.selesaikanWaypoint),
        headers: headers,
        body: jsonEncode({
          'truckId': _truckId,
          'waypointId': target['id'],
          'latitude': _currentPos!.latitude,
          'longitude': _currentPos!.longitude,
        }),
      );
      final data = jsonDecode(res.body);

      if (!mounted) return;

      if (res.statusCode == 200 && data['success'] == true) {
        final selesaiId = data['data']['waypointSelesai']['id'].toString();
        final berikutnya = data['data']['waypointBerikutnya'];

        setState(() {
          for (final wp in _waypoints) {
            if (wp['id'] == selesaiId) wp['status'] = 'SELESAI';
          }
          if (berikutnya != null) {
            final nextId = berikutnya['id'].toString();
            for (final wp in _waypoints) {
              if (wp['id'] == nextId) wp['status'] = 'SEDANG_DITUJU';
            }
          }
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['message'] ?? 'Titik berhasil diselesaikan'),
            backgroundColor: Colors.green.shade600,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['message'] ?? 'Gagal menyelesaikan titik'),
            backgroundColor: Colors.orange.shade700,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal terhubung ke server. Coba lagi.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _selesaikanRuteKeseluruhan() async {
    if (_truckId == null) return;

    setState(() => _isSubmitting = true);
    try {
      final headers = await ApiClient.authHeaders();
      final res = await http.post(
        Uri.parse(ApiConfig.selesaiKerja),
        headers: headers,
        body: jsonEncode({'truckId': _truckId}),
      );
      final data = jsonDecode(res.body);

      if (!mounted) return;

      if (res.statusCode == 200 && data['success'] == true) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['message'] ?? 'Rute hari ini selesai!'),
            backgroundColor: Colors.green.shade600,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['message'] ?? 'Gagal menutup rute hari ini'),
            backgroundColor: Colors.orange.shade700,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal terhubung ke server. Coba lagi.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: Text('Rute Harian${_plateNumber.isNotEmpty ? " • $_plateNumber" : ""}'),
        backgroundColor: Colors.indigo.shade600,
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? _buildEmptyState()
              : _buildContent(),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route_rounded, size: 72, color: Colors.grey.shade400),
            const SizedBox(height: 20),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade700, fontSize: 15, height: 1.4),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _loadRouteData,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Coba Lagi'),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo.shade600, foregroundColor: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    final selesaiCount = _waypoints.where((wp) => wp['status'] == 'SELESAI').length;
    final total = _waypoints.length;
    final target = _currentTarget;
    final dist = _distanceToTarget;

    return Column(
      children: [
        // ── PETA ────────────────────────────────────────────────
        SizedBox(
          height: 240,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _waypoints.isNotEmpty
                      ? LatLng((_waypoints.first['lat'] as num).toDouble(),
                          (_waypoints.first['lng'] as num).toDouble())
                      : const LatLng(2.3333, 99.0667),
                  initialZoom: 14,
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.toba.bersih',
                  ),
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _waypoints
                            .map((wp) => LatLng((wp['lat'] as num).toDouble(), (wp['lng'] as num).toDouble()))
                            .toList(),
                        strokeWidth: 4,
                        color: Colors.indigo.shade300,
                      ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      ..._waypoints.map((wp) {
                        final status = wp['status'];
                        final color = status == 'SELESAI'
                            ? Colors.green
                            : status == 'SEDANG_DITUJU'
                                ? Colors.indigo
                                : Colors.grey;
                        return Marker(
                          point: LatLng((wp['lat'] as num).toDouble(), (wp['lng'] as num).toDouble()),
                          width: 36,
                          height: 36,
                          child: CircleAvatar(
                            backgroundColor: color,
                            child: Text(
                              '${wp['order']}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        );
                      }),
                      if (_currentPos != null)
                        Marker(
                          point: _currentPos!,
                          width: 40,
                          height: 40,
                          child: const Icon(Icons.drive_eta_rounded, color: Colors.blue, size: 32),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),

        // ── PROGRESS BAR ─────────────────────────────────────────
        Container(
          width: double.infinity,
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Progress Rute Hari Ini',
                    style: TextStyle(fontWeight: FontWeight.w800, color: Colors.grey.shade700, fontSize: 13),
                  ),
                  Text(
                    '$selesaiCount / $total titik',
                    style: TextStyle(fontWeight: FontWeight.w900, color: Colors.indigo.shade700, fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: total > 0 ? selesaiCount / total : 0,
                  minHeight: 8,
                  backgroundColor: Colors.grey.shade200,
                  color: Colors.indigo.shade600,
                ),
              ),
              // Ventilasi status telemetry GPS kecil (bukan snackbar spam):
              // hanya tampil kalau BUKAN 'live'.
              if (_pusherStatus != null && _pusherStatus != 'live') ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 14, color: Colors.orange),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _pusherStatus!,
                        style: TextStyle(
                          color: Colors.orange.shade800,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // ── DAFTAR TITIK (checklist) ─────────────────────────────
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            itemCount: _waypoints.length,
            itemBuilder: (context, index) => _buildWaypointTile(_waypoints[index]),
          ),
        ),

        // ── PANEL AKSI BAWAH ──────────────────────────────────────
        Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 16, offset: const Offset(0, -4))],
          ),
          child: _isRouteComplete
              ? SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    onPressed: _isSubmitting ? null : _selesaikanRuteKeseluruhan,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 18, height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.flag_rounded),
                    label: const Text(
                      'SELESAIKAN RUTE HARI INI',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 0.5),
                    ),
                  ),
                )
              : target == null
                  ? const SizedBox.shrink()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _isWithinRadius ? Icons.check_circle_rounded : Icons.social_distance_rounded,
                              size: 18,
                              color: _isWithinRadius ? Colors.green.shade600 : Colors.red.shade600,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                dist == null
                                    ? 'Mencari lokasi Anda...'
                                    : _isWithinRadius
                                        ? 'Anda sudah tiba di "${target['nama']}"'
                                        : 'Menuju "${target['nama']}" — ${dist.toStringAsFixed(0)} meter lagi',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: _isWithinRadius ? Colors.green.shade700 : Colors.red.shade700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton.icon(
                            onPressed: (_isWithinRadius && !_isSubmitting) ? _selesaikanTitikIni : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _isWithinRadius ? Colors.indigo.shade600 : Colors.grey.shade300,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Colors.grey.shade200,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            icon: _isSubmitting
                                ? const SizedBox(
                                    width: 18, height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : Icon(_isWithinRadius ? Icons.check_circle_outline : Icons.lock_rounded),
                            label: const Text(
                              'SELESAIKAN TITIK INI',
                              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 0.5),
                            ),
                          ),
                        ),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildWaypointTile(Map<String, dynamic> wp) {
    final status = wp['status'];
    final isSelesai = status == 'SELESAI';
    final isCurrent = status == 'SEDANG_DITUJU';

    final Color color = isSelesai ? Colors.green : (isCurrent ? Colors.indigo : Colors.grey);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isCurrent ? Colors.indigo.shade50 : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isCurrent ? Colors.indigo.shade200 : Colors.grey.shade200),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: color,
            child: isSelesai
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
                : Text('${wp['order']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  wp['nama'] ?? '-',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: isSelesai ? Colors.grey.shade500 : Colors.black87,
                    decoration: isSelesai ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isSelesai
                      ? 'Selesai'
                      : isCurrent
                          ? 'Sedang dituju'
                          : 'Menunggu giliran',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
