import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';

import 'driver_map_screen.dart'; // Sesuaikan import Peta Supir kamu
import 'daily_route_screen.dart'; // Layar rute harian (RouteTemplate/RouteWaypoint)
import 'package:toba_bersih/core/constant.dart';
import 'package:toba_bersih/core/api_client.dart';

class OperatorDashboardTab extends StatefulWidget {
  final String driverId;
  const OperatorDashboardTab({super.key, required this.driverId});

  @override
  State<OperatorDashboardTab> createState() => _OperatorDashboardTabState();
}

class _OperatorDashboardTabState extends State<OperatorDashboardTab> {
  List<dynamic> _tasks = [];
  bool _isLoading = true;
  String _driverName = "Supir Toba";

  // 🔥 Filter jenis tugas yang sedang dipilih: SEMUA, ADUAN, atau HARIAN
  String _selectedFilter = 'SEMUA';

  Position? _currentPosition;

  // 🔥 Progress rute harian (RouteTemplate/RouteWaypoint) — dipakai untuk
  // badge angka & kartu ringkasan di tab filter "Tugas Harian".
  bool _isLoadingRoute = true;
  bool _hasRouteToday = false;
  int _rutinTotal = 0;
  int _rutinSelesai = 0;

  @override
  void initState() {
    super.initState();
    _loadDriverName();
    _fetchMyTasks();
    _getCurrentLocation();
    _fetchRouteProgress();
  }

  Future<void> _fetchRouteProgress() async {
    if (mounted) setState(() => _isLoadingRoute = true);
    try {
      final headers = await ApiClient.authHeaders();

      final truckRes = await http.get(Uri.parse(ApiConfig.truckSaya), headers: headers);
      final truckData = jsonDecode(truckRes.body);

      if (truckRes.statusCode == 200 && truckData['success'] == true) {
        final truckId = truckData['data']['id'].toString();

        final progressRes = await http.get(
          Uri.parse(ApiConfig.progressWaypoint(truckId)),
          headers: headers,
        );
        final progressData = jsonDecode(progressRes.body);

        if (progressRes.statusCode == 200 && progressData['success'] == true) {
          final progress = progressData['data']['progress'];
          if (mounted) {
            setState(() {
              _hasRouteToday = true;
              _rutinTotal = progress['total'] ?? 0;
              _rutinSelesai = progress['selesai'] ?? 0;
            });
          }
          return;
        }
      }
      if (mounted) setState(() => _hasRouteToday = false);
    } catch (e) {
      debugPrint("Error fetching route progress: $e");
      if (mounted) setState(() => _hasRouteToday = false);
    } finally {
      if (mounted) setState(() => _isLoadingRoute = false);
    }
  }

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }
    if (permission == LocationPermission.deniedForever) return;

    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
    if (mounted) setState(() => _currentPosition = position);
  }

  String _calculateDistance(double targetLat, double targetLng) {
    if (_currentPosition == null) return "Mencari lokasi...";
    double distanceInMeters = Geolocator.distanceBetween(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
      targetLat,
      targetLng,
    );
    if (distanceInMeters > 1000)
      return "${(distanceInMeters / 1000).toStringAsFixed(1)} km dari Anda";
    return "${distanceInMeters.toStringAsFixed(0)} meter dari Anda";
  }

  Future<void> _loadDriverName() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted)
      setState(
        () => _driverName = prefs.getString('user_name') ?? "Supir Toba",
      );
  }

  Future<void> _fetchMyTasks() async {
    setState(() => _isLoading = true);
    try {
      // 🔥 PERBAIKAN: Ubah endpoint menjadi /api/penugasan?driverId=...
      final response = await http.get(
        Uri.parse(ApiConfig.penugasanByDriver(widget.driverId)),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (mounted) setState(() => _tasks = data['data'] ?? []);
      }
    } catch (e) {
      debugPrint("Error fetching tasks: $e");
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 🔥 FILTER: HANYA TAMPILKAN TUGAS YANG BELUM SELESAI
    final activeTasks = _tasks.where((t) => t['status'] != 'SELESAI').toList();

    // 🔥 Pisahkan berdasarkan jenis tugas untuk hitung badge angka
    final aduanTasks = activeTasks.where((t) => t['type'] == 'ADUAN').toList();
    final harianTasks = activeTasks
        .where((t) => t['type'] != 'ADUAN')
        .toList();

    // 🔥 Terapkan filter tombol yang sedang dipilih ke list yang ditampilkan
    final List<dynamic> displayedTasks;
    if (_selectedFilter == 'ADUAN') {
      displayedTasks = aduanTasks;
    } else if (_selectedFilter == 'HARIAN') {
      displayedTasks = harianTasks;
    } else {
      displayedTasks = activeTasks;
    }

    debugPrint(
      '[DASHBOARD DEBUG] filter=$_selectedFilter | total=${_tasks.length} '
      'aktif=${activeTasks.length} aduan=${aduanTasks.length} '
      'harianTasks(old)=${harianTasks.length} '
      'hasRouteToday=$_hasRouteToday rutin=$_rutinSelesai/$_rutinTotal '
      'displayedTasks=${displayedTasks.length} '
      'types=${_tasks.map((t) => t['type']).toList()}',
    );

    return RefreshIndicator(
      onRefresh: () async {
        await _getCurrentLocation();
        await _fetchMyTasks();
        await _fetchRouteProgress();
      },
      color: Colors.green.shade700,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 60, 24, 40),
              decoration: BoxDecoration(
                color: Colors.green.shade700,
                borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(40),
                  bottomRight: Radius.circular(40),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.green.withOpacity(0.3),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Halo, $_driverName!',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Semangat bertugas hari ini 💪',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          icon: const Icon(
                            Icons.notifications_active_rounded,
                            color: Colors.white,
                          ),
                          onPressed: () {},
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 15,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            Icons.local_shipping_rounded,
                            color: Colors.orange.shade700,
                            size: 36,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Tugas Aktif Saat Ini',
                                style: TextStyle(
                                  color: Colors.grey.shade500,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    '${activeTasks.length}',
                                    style: TextStyle(
                                      color: Colors.green.shade800,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Lokasi',
                                    style: TextStyle(
                                      color: Colors.black87,
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 32, 24, 16),
              child: Text(
                "Daftar Penugasan Anda",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: Colors.black87,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: _buildFilterButton(
                      label: 'Semua',
                      value: 'SEMUA',
                      count: activeTasks.length,
                      color: Colors.green.shade700,
                      icon: Icons.list_alt_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildFilterButton(
                      label: 'Tugas Aduan',
                      value: 'ADUAN',
                      count: aduanTasks.length,
                      color: Colors.orange.shade700,
                      icon: Icons.warning_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildFilterButton(
                      label: 'Tugas Harian',
                      value: 'HARIAN',
                      count: harianTasks.length +
                          (_hasRouteToday ? (_rutinTotal - _rutinSelesai) : 0),
                      color: Colors.indigo.shade600,
                      icon: Icons.route_rounded,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Builder(builder: (context) {
              final bool showRouteCard =
                  _selectedFilter != 'ADUAN' && (_isLoadingRoute || _hasRouteToday);

              // Jangan tampilkan pesan "kosong" kalau kartu rute di atas sudah
              // menunjukkan data asli — itu akan terlihat kontradiktif.
              final bool showEmptyState =
                  !_isLoading && displayedTasks.isEmpty && !showRouteCard;

              return Column(
                children: [
                  if (showRouteCard)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: _buildRouteCard(),
                    ),
                  if (_isLoading)
                    Padding(
                      padding: const EdgeInsets.all(40),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: Colors.green.shade700,
                        ),
                      ),
                    )
                  else if (showEmptyState)
                    _buildEmptyState()
                  else if (displayedTasks.isNotEmpty)
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: displayedTasks.length, // 🔥 Pakai displayedTasks
                      itemBuilder: (context, index) =>
                          _buildTaskCard(displayedTasks[index]),
                    ),
                ],
              );
            }),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  // 🔥 Tombol filter jenis tugas (Semua / Aduan / Harian) dengan badge angka
  Widget _buildFilterButton({
    required String label,
    required String value,
    required int count,
    required Color color,
    required IconData icon,
  }) {
    final bool isSelected = _selectedFilter == value;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        setState(() => _selectedFilter = value);
        // Refresh data rute setiap kali tab diganti, supaya tidak ada
        // kemungkinan data "nyangkut" dari state lama (mis. karena
        // hot-reload, atau rute baru dibuat admin setelah halaman dibuka).
        if (value == 'HARIAN' || value == 'SEMUA') {
          _fetchRouteProgress();
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? color : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? color : Colors.grey.shade300,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: color.withOpacity(0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: isSelected ? Colors.white : color,
                ),
                const SizedBox(width: 6),
                // 🔥 Badge angka jumlah tugas untuk kategori ini
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Colors.white.withOpacity(0.25)
                        : color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: isSelected ? Colors.white : color,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isSelected ? Colors.white : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 🔥 Kartu ringkasan Rute Harian (RouteTemplate/RouteWaypoint) — pengganti
  // daftar tugas per-titik lama yang sebelumnya rusak (type: RUTIN).
  Widget _buildRouteCard() {
    if (_isLoadingRoute) {
      return Padding(
        padding: const EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator(color: Colors.indigo.shade600)),
      );
    }

    if (!_hasRouteToday) {
      return Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(color: Colors.indigo.shade50, shape: BoxShape.circle),
              child: Icon(Icons.route_rounded, size: 52, color: Colors.indigo.shade300),
            ),
            const SizedBox(height: 20),
            const Text(
              "Tidak Ada Rute Harian",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.black87),
            ),
            const SizedBox(height: 8),
            Text(
              "Belum ada jadwal rute harian untuk truk Anda hari ini. Hubungi admin jika ini tidak sesuai.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade500, height: 1.5, fontSize: 13),
            ),
          ],
        ),
      );
    }

    final remaining = _rutinTotal - _rutinSelesai;
    final isComplete = remaining <= 0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 15, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(16)),
                child: Icon(Icons.route_rounded, color: Colors.indigo.shade600, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Rute Harian',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Colors.black87),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isComplete ? 'Semua titik selesai! 🎉' : '$_rutinSelesai dari $_rutinTotal titik selesai',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isComplete ? Colors.green.shade700 : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: _rutinTotal > 0 ? _rutinSelesai / _rutinTotal : 0,
              minHeight: 8,
              backgroundColor: Colors.grey.shade200,
              color: isComplete ? Colors.green.shade600 : Colors.indigo.shade600,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: isComplete ? Colors.green.shade600 : Colors.indigo.shade600,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () async {
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const DailyRouteScreen()),
                );
                await _fetchRouteProgress();
                if (result == true) _fetchMyTasks();
              },
              icon: Icon(isComplete ? Icons.visibility_rounded : Icons.navigation_rounded),
              label: Text(
                isComplete
                    ? 'LIHAT RUTE HARI INI'
                    : (_rutinSelesai > 0 ? 'LANJUTKAN RUTE' : 'MULAI RUTE HARIAN'),
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 0.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.all(40.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.task_alt_rounded,
              size: 60,
              color: Colors.green.shade400,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            _selectedFilter == 'ADUAN'
                ? "Tidak Ada Tugas Aduan"
                : _selectedFilter == 'HARIAN'
                ? "Tidak Ada Tugas Harian"
                : "Tidak Ada Tugas Aktif",
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _selectedFilter == 'ADUAN'
                ? "Belum ada laporan aduan warga yang ditugaskan ke Anda."
                : _selectedFilter == 'HARIAN'
                ? "Belum ada jadwal rute harian yang ditugaskan ke Anda."
                : "Semua tugas hari ini sudah selesai atau admin belum memberikan tugas baru.",
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.grey.shade500,
              height: 1.5,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskCard(Map<String, dynamic> task) {
    bool isAduan = task['type'] == 'ADUAN';
    Color themeColor = isAduan
        ? Colors.orange.shade700
        : Colors.indigo.shade600;
    String timeStr = "Waktu tidak diketahui";
    if (task['scheduledAt'] != null) {
      DateTime dt = DateTime.parse(task['scheduledAt']).toLocal();
      timeStr =
          "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} WIB";
    }

    Color statusColor = Colors.grey;
    String statusStr = task['status'] ?? 'DITUGASKAN';
    if (statusStr == 'DITUGASKAN') statusColor = Colors.blue.shade600;
    if (statusStr == 'BEKERJA' || statusStr == 'DALAM_PERJALANAN')
      statusColor = Colors.amber.shade700;

    double lat = task['latitude'] != null
        ? double.tryParse(task['latitude'].toString()) ?? 2.3333
        : 2.3333;
    double lng = task['longitude'] != null
        ? double.tryParse(task['longitude'].toString()) ?? 99.0667
        : 99.0667;
    String distanceStr = _calculateDistance(lat, lng);

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: themeColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isAduan ? Icons.warning_rounded : Icons.route_rounded,
                        size: 14,
                        color: themeColor,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isAduan ? 'ADUAN WARGA' : 'RUTE RUTIN',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: themeColor,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusStr.replaceAll('_', ' '),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, thickness: 1),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    Icons.location_on_rounded,
                    color: Colors.red.shade600,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task['location'] ?? 'Lokasi tidak diketahui',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          color: Colors.black87,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.access_time_filled_rounded,
                            size: 14,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            "Jadwal: $timeStr",
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.directions_car_rounded,
                            size: 14,
                            color: Colors.blue.shade400,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            distanceStr,
                            style: TextStyle(
                              color: Colors.blue.shade700,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (task['notes'] != null &&
                task['notes'].toString().isNotEmpty) ...[
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  border: Border.all(color: Colors.orange.shade100),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.info_rounded,
                          size: 16,
                          color: Colors.orange.shade800,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          "Catatan Admin",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: Colors.orange.shade800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      task['notes'],
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.orange.shade900,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: themeColor,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () async {
                  // 🔥 TUNGGU HASIL KEMBALIAN DARI PETA
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => DriverMapScreen(
                        taskId: task['id']
                            .toString(), // 🔥 WAJIB KIRIM ID TUGAS KE PETA
                        destinationLat: lat,
                        destinationLng: lng,
                        destinationName: task['location'] ?? 'Lokasi Tujuan',
                        taskType: task['type'] ?? 'RUTE',
                      ),
                    ),
                  );

                  // 🔥 JIKA PETA MEMBERI KABAR "TRUE" (TUGAS SELESAI), REFRESH LIST!
                  if (result == true) {
                    _fetchMyTasks();
                  }
                },
                icon: const Icon(Icons.navigation_rounded, color: Colors.white),
                label: const Text(
                  'MULAI TUGAS & NAVIGASI',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
