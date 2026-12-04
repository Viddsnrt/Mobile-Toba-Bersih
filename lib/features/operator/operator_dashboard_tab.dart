import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';

import 'driver_map_screen.dart'; // Sesuaikan import Peta Supir kamu
import 'daily_route_screen.dart';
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

  // 🔥 FILTER UTAMA: Kategori Tugas (SEMUA, ADUAN, RUTIN)
  String _primaryFilter = 'SEMUA';
  
  // 🔥 FILTER KEDUA: Status Tugas (BELUM_SELESAI, SELESAI)
  String _secondaryFilter = 'BELUM_SELESAI';

  Position? _currentPosition;

  @override
  void initState() {
    super.initState();
    _loadDriverName();
    _fetchMyTasks();
    _getCurrentLocation();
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
    if (distanceInMeters > 1000) {
      return "${(distanceInMeters / 1000).toStringAsFixed(1)} km dari Anda";
    }
    return "${distanceInMeters.toStringAsFixed(0)} meter dari Anda";
  }

  Future<void> _loadDriverName() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () => _driverName = prefs.getString('user_name') ?? "Supir Toba",
      );
    }
  }

  Future<void> _fetchMyTasks() async {
    setState(() => _isLoading = true);
    try {
      final response = await http.get(
        Uri.parse(ApiConfig.penugasanByDriver(widget.driverId)),
        headers: await ApiClient.authHeaders(),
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
    // 1. Filter Data Berdasarkan STATUS (Belum Selesai / Selesai)
    final filteredByStatus = _tasks.where((t) {
      if (_secondaryFilter == 'BELUM_SELESAI') {
        return t['status'] != 'SELESAI';
      } else {
        return t['status'] == 'SELESAI';
      }
    }).toList();

    // 2. Hitung jumlah untuk badge di Filter Utama 
    // (Angka badge berubah sesuai status selesai/belum selesai)
    final int countSemua = filteredByStatus.length;
    final int countAduan = filteredByStatus.where((t) => t['type'] == 'ADUAN').length;
    final int countRutin = filteredByStatus.where((t) => t['type'] != 'ADUAN').length;

    // 3. Filter Data Berdasarkan KATEGORI (Semua / Aduan / Rutin)
    final List<dynamic> displayedTasks = filteredByStatus.where((t) {
      if (_primaryFilter == 'ADUAN') return t['type'] == 'ADUAN';
      if (_primaryFilter == 'RUTIN') return t['type'] != 'ADUAN';
      return true; // SEMUA
    }).toList();

    // Hitung total tugas aktif yang belum selesai untuk ditampilkan di kartu atas
    final int totalActiveTasks = _tasks.where((t) => t['status'] != 'SELESAI').length;

    return RefreshIndicator(
      onRefresh: () async {
        await _getCurrentLocation();
        await _fetchMyTasks();
      },
      color: Colors.green.shade700,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // HEADER & PROFIL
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
                  // KARTU TUGAS AKTIF SAAT INI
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
                                'Tugas Aktif (Belum Selesai)',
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
                                    '$totalActiveTasks',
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
            // 🔥 Jalur RUTE HARIAN — sebelumnya tidak pernah dibuka dari
            // mana pun (DailyRouteScreen orphan). Tanpa ini, telemetry GPS
            // real-time armada tidak pernah menyala (pusher start di layar
            // itu, bukan di kartu tugas ADUAN).
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final ok = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute(builder: (_) => const DailyRouteScreen()),
                    );
                    if (ok == true) _fetchMyTasks();
                  },
                  icon: const Icon(Icons.route_rounded, size: 20),
                  label: const Text(
                    'RUTE HARIAN HARI INI • MULAI KERJA',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 0.5),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    elevation: 0,
                  ),
                ),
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
            
            // 🔥 FILTER UTAMA (KATEGORI TUGAS)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: _buildPrimaryFilterButton(
                      label: 'Semua',
                      value: 'SEMUA',
                      count: countSemua,
                      color: Colors.green.shade700,
                      icon: Icons.list_alt_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildPrimaryFilterButton(
                      label: 'Aduan',
                      value: 'ADUAN',
                      count: countAduan,
                      color: Colors.orange.shade700,
                      icon: Icons.warning_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildPrimaryFilterButton(
                      label: 'Rutin',
                      value: 'RUTIN',
                      count: countRutin,
                      color: Colors.indigo.shade600,
                      icon: Icons.route_rounded,
                    ),
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 16),
            
            // 🔥 FILTER KEDUA (STATUS TUGAS)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: _buildSecondaryFilterTab(
                      label: 'Belum Selesai',
                      value: 'BELUM_SELESAI',
                      icon: Icons.pending_actions_rounded,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildSecondaryFilterTab(
                      label: 'Selesai',
                      value: 'SELESAI',
                      icon: Icons.check_circle_rounded,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            
            // 🔥 LIST DAFTAR TUGAS
            Builder(builder: (context) {
              final bool showEmptyState = !_isLoading && displayedTasks.isEmpty;

              return Column(
                children: [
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
                      itemCount: displayedTasks.length,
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

  // 🔥 WIDGET TOMBOL FILTER UTAMA (KATEGORI)
  Widget _buildPrimaryFilterButton({
    required String label,
    required String value,
    required int count,
    required Color color,
    required IconData icon,
  }) {
    final bool isSelected = _primaryFilter == value;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        setState(() => _primaryFilter = value);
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

  // 🔥 WIDGET TOMBOL FILTER KEDUA (STATUS)
  Widget _buildSecondaryFilterTab({
    required String label,
    required String value,
    required IconData icon,
  }) {
    final bool isSelected = _secondaryFilter == value;
    final Color activeColor = Colors.grey.shade800;

    return GestureDetector(
      onTap: () {
        setState(() => _secondaryFilter = value);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isSelected ? activeColor : Colors.grey.shade300,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? Colors.white : Colors.grey.shade600,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isSelected ? Colors.white : Colors.grey.shade700,
              ),
            ),
          ],
        ),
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
            _secondaryFilter == 'BELUM_SELESAI'
                ? "Semua Tugas Selesai!"
                : "Belum Ada Tugas Selesai",
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _secondaryFilter == 'BELUM_SELESAI'
                ? "Hebat! Semua tugas pada kategori ini sudah selesai atau admin belum memberikan tugas baru."
                : "Anda belum menyelesaikan tugas apapun pada kategori ini.",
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
    bool isSelesai = task['status'] == 'SELESAI';

    Color themeColor = isAduan ? Colors.orange.shade700 : Colors.indigo.shade600;
    
    String timeStr = "Waktu tidak diketahui";
    if (task['scheduledAt'] != null) {
      DateTime dt = DateTime.parse(task['scheduledAt']).toLocal();
      timeStr =
          "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} WIB";
    }

    Color statusColor = Colors.grey;
    String statusStr = task['status'] ?? 'DITUGASKAN';
    if (statusStr == 'DITUGASKAN') statusColor = Colors.blue.shade600;
    if (statusStr == 'BEKERJA' || statusStr == 'DALAM_PERJALANAN') {
      statusColor = Colors.amber.shade700;
    }
    if (isSelesai) {
      statusColor = Colors.green.shade600;
    }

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
                  backgroundColor: isSelesai ? Colors.grey.shade300 : themeColor,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: isSelesai
                    ? null 
                    : () async {
                        final result = await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => DriverMapScreen(
                              taskId: task['id'].toString(),
                              destinationLat: lat,
                              destinationLng: lng,
                              destinationName:
                                  task['location'] ?? 'Lokasi Tujuan',
                              taskType: task['type'] ?? 'RUTE',
                            ),
                          ),
                        );

                        if (result == true) {
                          _fetchMyTasks();
                        }
                      },
                icon: Icon(
                  isSelesai ? Icons.check_circle_rounded : Icons.navigation_rounded, 
                  color: isSelesai ? Colors.grey.shade600 : Colors.white
                ),
                label: Text(
                  isSelesai ? 'TUGAS SELESAI' : 'MULAI TUGAS & NAVIGASI',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    color: isSelesai ? Colors.grey.shade600 : Colors.white,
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