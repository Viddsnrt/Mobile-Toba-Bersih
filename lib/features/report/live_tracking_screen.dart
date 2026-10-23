import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
// 🔥 IMPORT SOCKET.IO UNTUK MENERIMA LOKASI REAL-TIME
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:toba_bersih/core/constant.dart';

class LiveTrackingScreen extends StatefulWidget {
  final double truckLat;
  final double truckLng;
  final String truckName;
  final String? statusText;
  // 🔥 ID truk yang sedang dilacak. Dipakai untuk menyaring event
  // Socket.IO 'truck_location_update' — server menyiarkan event ini
  // untuk SEMUA truk, jadi tanpa filter ini, posisi truk lain bisa
  // "menimpa" marker truk yang sedang dilihat warga (terjadi kalau
  // ada lebih dari 1 truk bertugas hari ini).
  final String? truckId;

  const LiveTrackingScreen({
    super.key,
    required this.truckLat,
    required this.truckLng,
    required this.truckName,
    this.statusText,
    this.truckId,
  });

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen>
    with TickerProviderStateMixin {
  late LatLng _currentTruckPos;
  final MapController _mapController = MapController();

  IO.Socket? socket;

  // ── Animasi marker (lerp antar ping supaya truk tidak "teleport") ──
  late final AnimationController _moveCtl;
  Tween<LatLng>? _moveTween;

  // ── Status koneksi socket + waktu update posisi terakhir ──
  String _socketStatus = 'connecting'; // connecting | connected | disconnected
  DateTime? _lastPingAt;
  Timer? _statusTicker;

  // Set true ketika server menyiarkan 'truck_status_update' AVAILABLE
  // → truk sudah selesai tugas, marker tidak perlu dihitung pindah lagi.
  bool _isSelesai = false;

  @override
  void initState() {
    super.initState();
    // Set posisi awal dari data saat tombol "Lacak" diklik
    _currentTruckPos = LatLng(widget.truckLat, widget.truckLng);
    _moveCtl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
      value: 1.0,
    );
    // Rebuild 1 dtk sekali untuk teks "posisi X dtk lalu".
    _statusTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _initSocket();
  }

  // 📡 FUNGSI UNTUK MENDENGARKAN PERGERAKAN SUPIR
  void _initSocket() {
    socket = IO.io(ApiConfig.socketUrl, <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': false,
    });

    socket!.connect();

    socket!.on('connect', (_) {
      if (mounted) setState(() => _socketStatus = 'connected');
    });
    socket!.on('disconnect', (_) {
      if (mounted) setState(() => _socketStatus = 'disconnected');
    });
    socket!.on('connect_error', (_) {
      if (mounted) setState(() => _socketStatus = 'disconnected');
    });

    // Pastikan event ini sama dengan yang dipancarkan oleh Node.js kamu
    socket!.on('truck_location_update', (data) {
      if (!mounted || data == null) return;

      // 🔥 Server menyiarkan event ini untuk SEMUA truk yang sedang
      // aktif; filter biar update truk lain tidak menimpa marker truk ini.
      if (widget.truckId != null &&
          data['truckId'] != null &&
          data['truckId'].toString() != widget.truckId) {
        return;
      }

      final newTarget = LatLng(
        double.parse(data['latitude'].toString()),
        double.parse(data['longitude'].toString()),
      );

      setState(() {
        _moveTween = Tween<LatLng>(begin: _currentTruckPos, end: newTarget);
        _currentTruckPos = newTarget;
        _lastPingAt = DateTime.now();
      });
      _mapController.move(newTarget, _mapController.camera.zoom);
      _moveCtl.forward(from: 0.0);
    });

    // Truk selesai tugas → server broadcast status AVAILABLE.
    // Kalau truk lain yang selesai, abaikan (sama persis dengan filter lokasi).
    socket!.on('truck_status_update', (data) {
      if (!mounted || data == null || _isSelesai) return;
      if (widget.truckId != null &&
          data['truckId'] != null &&
          data['truckId'].toString() != widget.truckId) {
        return;
      }
      if (data['status'] != null && data['status'].toString() == 'AVAILABLE') {
        setState(() => _isSelesai = true);
      }
    });
  }

  LatLng get _markerPoint {
    final tween = _moveTween;
    if (tween != null && _moveCtl.isAnimating) {
      return tween.evaluate(CurvedAnimation(parent: _moveCtl, curve: Curves.linear));
    }
    return _currentTruckPos;
  }

  String get _statusText {
    if (_socketStatus == 'disconnected') return 'Koneksi live terputus — mencoba lagi…';
    if (_socketStatus == 'connecting') return 'Menghubungkan ke server live…';
    if (_isSelesai) return 'Truk telah selesai tugas untuk laporan ini.';
    if (_lastPingAt == null) return widget.statusText ?? 'Menunggu posisi pertama truk…';
    final s = DateTime.now().difference(_lastPingAt!).inSeconds.clamp(0, 999);
    final base = widget.statusText ?? 'Live GPS aktif';
    return '$base • posisi terkirim ${s < 5 ? 'baru saja' : '$s dtk lalu'}';
  }


  @override
  void dispose() {
    _statusTicker?.cancel();
    _moveCtl.dispose();
    socket?.disconnect();
    socket?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Lacak Truk DLH',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: Stack(
        children: [
          // 1. LAYER PETA
          FlutterMap(
            mapController:
                _mapController, // Pasang controller untuk menggerakkan kamera
            options: MapOptions(
              initialCenter: _currentTruckPos,
              initialZoom: 16.0,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.toba_bersih',
              ),
              // Layer Marker — dibungkus AnimatedBuilder supaya PIN
              // (posisi point di peta) ikut ter-lerp halus antar ping,
              // bukan "teleport" tiap 5 detik.
              AnimatedBuilder(
                animation: _moveCtl,
                builder: (context, _) => MarkerLayer(
                  markers: [
                    Marker(
                      point: _markerPoint,
                      width: 60,
                      height: 60,
                      child: const Icon(
                        Icons.local_shipping_rounded,
                        color: Colors.green,
                        size: 36,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // 2. PANEL INFO BAWAH
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(32),
                  topRight: Radius.circular(32),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -5),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 24),

                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.local_shipping_rounded,
                          color: Colors.green.shade700,
                          size: 30,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.truckName,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 4),
                            // Info status/progress dari backend (jarak/rute/
                            // titik selesai) + status koneksi socket live.
                            Row(
                              children: [
                                Icon(
                                  _socketStatus == 'connected'
                                      ? Icons.sensors_rounded
                                      : Icons.wifi_off_rounded,
                                  size: 14,
                                  color: _socketStatus == 'connected'
                                      ? Colors.blue
                                      : Colors.orange,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _statusText,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.blue.shade700,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                      },
                      icon: const Icon(
                        Icons.check_circle_rounded,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'Tutup Pelacakan',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
