import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart'; // 🔥 IMPORT PROVIDER

// 🔥 IMPORT FIREBASE UNTUK NOTIFIKASI
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'firebase_options.dart';

// Sesuaikan nama 'toba_bersih' dengan nama project di pubspec.yaml kamu
import 'package:toba_bersih/features/report/report_screen.dart';
import 'package:toba_bersih/features/history/history_screen.dart';
import 'package:toba_bersih/features/profile/profile_screen.dart';
import 'package:toba_bersih/features/onboarding/splash_screen.dart';
import 'package:toba_bersih/features/report/live_tracking_screen.dart';
import 'package:toba_bersih/core/constant.dart';
import 'package:toba_bersih/core/api_client.dart';

// ==========================================
// 🔥 1. STATE MANAGEMENT PROFESIONAL (PROVIDER)
// Memisahkan logika API dari tampilan (UI)
// ==========================================
class DashboardProvider extends ChangeNotifier {
  List<dynamic> _reports = [];
  int _totalLaporan = 0;
  int _laporanDiproses = 0;
  int _laporanSelesai = 0;
  bool _isLoading = true;

  // 🔥 TAMBAHAN VARIABEL UNTUK DATA USER DINAMIS
  String _userAddress = "Memuat lokasi..."; 
  String _userName = "Warga Toba";

  List<dynamic> get reports => _reports;
  int get totalLaporan => _totalLaporan;
  int get laporanDiproses => _laporanDiproses;
  int get laporanSelesai => _laporanSelesai;
  bool get isLoading => _isLoading;
  String get userAddress => _userAddress; // Getter alamat
  String get userName => _userName;       // Getter nama

  Future<void> fetchDashboardData() async {
    _isLoading = true;
    notifyListeners(); 

    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? savedUserId = prefs.getString('userId');
      
      // 🔥 AMBIL DATA DARI PENYIMPANAN LOKAL (Disimpan saat Login/Edit Profil)
      _userName = prefs.getString('user_name') ?? "Warga Toba";
      
      // Ambil nama jalan detail ATAU setidaknya nama kelurahannya
      String detailAddress = prefs.getString('user_address') ?? '';
      String wilayahName = prefs.getString('user_wilayah_name') ?? 'Balige';
      
      if (detailAddress.isNotEmpty) {
        _userAddress = detailAddress; // Prioritaskan alamat detail
      } else {
        _userAddress = wilayahName;
      }

      if (savedUserId == null) return;

      final response = await http.get(
        Uri.parse(ApiConfig.laporanByUser(savedUserId)),
        headers: await ApiClient.authHeaders(),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> reportsData = data['data'];

        _reports = reportsData;
        _totalLaporan = reportsData.length;
        _laporanDiproses = reportsData.where((r) => r['status'] == 'PENDING' || r['status'] == 'DIPROSES' || r['status'] == 'DITINDAKLANJUTI').length;
        _laporanSelesai = reportsData.where((r) => r['status'] == 'SELESAI').length;
      }
    } catch (e) {
      debugPrint("Error fetching dashboard: $e");
    } finally {
      _isLoading = false;
      notifyListeners(); 
    }
  }
}

class NotificationProvider extends ChangeNotifier {
  List<dynamic> _notifications = [];
  bool _isLoading = true;

  List<dynamic> get notifications => _notifications;
  bool get isLoading => _isLoading;

  Future<void> fetchNotifications() async {
    _isLoading = true;
    notifyListeners();

    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? userId = prefs.getString('userId');

      if (userId == null) return;

      final response = await http.get(
        Uri.parse(ApiConfig.notifikasiUser(userId)),
        headers: await ApiClient.authHeaders(),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _notifications = data['data'];
      }
    } catch (e) {
      debugPrint("Error fetching notifications: $e");
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}

// ==========================================
// 🔥 FUNGSI PENANGKAP NOTIFIKASI BACKGROUND
// ==========================================
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  debugPrint("Menerima notifikasi Background: ${message.messageId}");
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  FirebaseMessaging messaging = FirebaseMessaging.instance;
  await messaging.requestPermission(alert: true, badge: true, sound: true);
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
      ],
      child: const TobaBersihApp(),
    ),
  );
}

class TobaBersihApp extends StatelessWidget {
  const TobaBersihApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Toba Bersih',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        primarySwatch: Colors.green,
        primaryColor: const Color(0xFF2D7B3F),
        scaffoldBackgroundColor: const Color(0xFFF8FAFB),
        fontFamily: 'Roboto',
      ),
      home: const SplashScreen(),
    );
  }
}

// ==========================================
// 2. MAIN SCREEN (NAVIGASI)
// ==========================================
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  final List<Widget> _pages = [
    const DashboardScreen(),
    const ReportScreen(),
    const HistoryScreen(),
    const ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _setupForegroundNotifications();
  }

  void _setupForegroundNotifications() {
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (message.notification != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message.notification!.title ?? 'Notifikasi Baru',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(message.notification!.body ?? ''),
              ],
            ),
            backgroundColor: const Color(0xFF2D7B3F),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.02, 0.0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey<int>(_currentIndex),
          child: _pages[_currentIndex],
        ),
      ),

      // 🔥 PENYEMPURNAAN BOTTOM NAVIGATION BAR (TARGET NILAI 4)
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: (index) => setState(() => _currentIndex = index),
          type: BottomNavigationBarType.fixed,
          backgroundColor: Colors.transparent,
          elevation: 0,
          selectedItemColor: const Color(0xFF2D7B3F),
          unselectedItemColor: Colors.grey.shade400,

          // 🔥 Animasi Skala Ikon (Responsive Icon)
          selectedIconTheme: const IconThemeData(
            size: 28,
          ), // Membesar saat aktif
          unselectedIconTheme: const IconThemeData(size: 24), // Ukuran normal
          // 🔥 Animasi Teks membesar/menebal
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 11,
          ),

          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home_rounded),
              label: 'Beranda',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.add_a_photo_outlined),
              activeIcon: Icon(Icons.add_a_photo_rounded),
              label: 'Lapor',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.history_outlined),
              activeIcon: Icon(Icons.history_rounded),
              label: 'Riwayat',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person_rounded),
              label: 'Profil',
            ),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// 3. DASHBOARD SCREEN (MENGGUNAKAN PROVIDER)
// ==========================================
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DashboardProvider>().fetchDashboardData();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return Scaffold(
      appBar: AppBar(
  elevation: 0,
  backgroundColor: const Color(0xFF2D7B3F),
  title: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        // 🔥 PERBAIKAN: Mengambil Nama User dari Provider
        'Halo, ${provider.userName.split(' ')[0]}! 👋', // .split(' ')[0] untuk ambil nama panggilan depan saja
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w900,
          color: Colors.white,
        ),
      ),
      const Text(
        'Mari jaga kebersihan lingkungan',
        style: TextStyle(fontSize: 12, color: Colors.white70),
      ),
    ],
  ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.notifications_none_rounded,
              color: Colors.white,
            ),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NotificationScreen()),
            ),
          ),
        ],
      ),
      body: provider.isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF2D7B3F)),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const InfoBannerWidget(),
                  const SizedBox(height: 28),

                  const Text(
                    'Pengangkutan Hari Ini',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 12),
                  const TrackingWidget(),
                  const SizedBox(height: 28),

                  const Text(
                    'Statistik Laporan Kamu',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 12),
                  StatisticsWidget(provider: provider),
                  const SizedBox(height: 28),

                  const Text(
                    'Laporan Terbaru',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                  RecentReportsWidget(reports: provider.reports),
                ],
              ),
            ),
    );
  }
}

// ==========================================
// 4. KUMPULAN WIDGET MODULAR
// ==========================================
class InfoBannerWidget extends StatelessWidget {
  const InfoBannerWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2D7B3F), Color(0xFF38A050)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.25),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.eco_rounded, color: Colors.white, size: 32),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Toba Bersih = Toba Sehat',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'Pisahkan sampah organik & anorganik.',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.92),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class TrackingWidget extends StatelessWidget {
  const TrackingWidget({super.key});

  @override
  Widget build(BuildContext context) {
    // 🔥 Panggil provider untuk mendapatkan alamat dinamis
    final provider = context.watch<DashboardProvider>();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.location_on_rounded, color: Color(0xFF2D7B3F)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  // 🔥 TAMPILKAN ALAMAT ASLI DARI USER
                  'Rute Truk: ${provider.userAddress}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _lacakTrukBertugas(context),
              icon: const Icon(Icons.map_rounded),
              label: const Text('Lacak Truk Bertugas', style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2D7B3F),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 Panggil GET /api/tracking/wilayah-saya — backend sekarang
  // mengembalikan SEMUA truk yang punya RouteTemplate aktif HARI INI
  // (array), apapun wilayahnya. Sebelumnya endpoint ini hanya mencari
  // 1 truk yang cocok dengan wilayah (locationId) warga via data
  // Pelanggan — tapi banyak akun warga belum punya data Pelanggan
  // lengkap, jadi selalu gagal dengan pesan "data pelanggan tidak
  // ditemukan". Sambil data wilayah warga belum rapi, kita tampilkan
  // semua truk yang bertugas dulu supaya fiturnya tetap berguna.
  Future<void> _lacakTrukBertugas(BuildContext context) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator(color: Color(0xFF2D7B3F))),
    );

    try {
      final headers = await ApiClient.authHeaders();
      final res = await http.get(Uri.parse(ApiConfig.wilayahSaya), headers: headers);
      final data = jsonDecode(res.body);

      if (!context.mounted) return;
      Navigator.pop(context); // tutup loading

      if (res.statusCode == 200 && data['success'] == true) {
        final List<dynamic> trukList = data['data'] ?? [];

        if (trukList.isEmpty) {
          _showInfoDialog(
            context,
            'Belum Ada Armada Bertugas',
            'Belum ada armada yang dijadwalkan bertugas hari ini.',
          );
          return;
        }

        if (trukList.length == 1) {
          // Cuma 1 truk bertugas hari ini → langsung buka peta, tidak
          // perlu repot pilih dulu.
          _bukaLiveTracking(context, trukList.first);
        } else {
          _pilihTrukBertugas(context, trukList);
        }
      } else if (res.statusCode == 404) {
        _showInfoDialog(
          context,
          'Belum Ada Armada Bertugas',
          data['message'] ?? 'Belum ada armada yang dijadwalkan bertugas hari ini.',
        );
      } else {
        _showInfoDialog(context, 'Gagal Memuat Data', data['message'] ?? 'Terjadi kesalahan pada server.');
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context); // tutup loading kalau masih terbuka
        _showInfoDialog(context, 'Gagal Terhubung', 'Periksa koneksi internet Anda dan coba lagi.');
      }
    }
  }

  // 🔥 Beberapa truk bertugas hari ini → biarkan warga pilih salah
  // satu dulu lewat bottom sheet, baru buka peta live tracking-nya.
  void _pilihTrukBertugas(BuildContext context, List<dynamic> trukList) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Pilih Truk Bertugas Hari Ini',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: trukList.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final d = trukList[i];
                    final progress = d['progress'] ?? {};
                    final int total = progress['total'] ?? 0;
                    final String subtitle = total > 0
                        ? '${progress['selesai']}/$total titik selesai'
                        : 'Supir: ${d['supir'] ?? '-'}';
                    return ListTile(
                      leading: const Icon(Icons.local_shipping_rounded, color: Color(0xFF2D7B3F)),
                      title: Text(
                        '${d['armada'] ?? '-'} • ${d['wilayah'] ?? '-'}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(subtitle),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _bukaLiveTracking(context, d);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  // 🔥 Buka LiveTrackingScreen untuk satu objek truk dari response API.
  void _bukaLiveTracking(BuildContext context, Map<String, dynamic> d) {
    final lokasi = d['lokasiSaatIni'] ?? {};

    double? lat = lokasi['lat'] != null ? double.tryParse(lokasi['lat'].toString()) : null;
    double? lng = lokasi['lng'] != null ? double.tryParse(lokasi['lng'].toString()) : null;
    bool posisiBelumAda = lat == null || lng == null;

    // Truk belum pernah mengirim ping GPS hari ini (mis. supir belum
    // "Mulai Kerja") → fallback ke titik tengah wilayah biar peta tidak
    // kosong, dan beri tahu pengguna lewat status text di bawah.
    lat ??= 2.3333;
    lng ??= 99.0667;

    final progress = d['progress'] ?? {};
    final int total = progress['total'] ?? 0;
    final String progressText = total > 0
        ? '${progress['selesai']}/$total titik selesai'
            '${progress['sedangMenuju'] != null ? " • Menuju: ${progress['sedangMenuju']}" : ""}'
        : 'Rute: ${d['rute'] ?? '-'}';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LiveTrackingScreen(
          truckId: d['truckId']?.toString(),
          truckLat: lat!,
          truckLng: lng!,
          truckName: 'Truk ${d['armada'] ?? '-'} • ${d['supir'] ?? '-'} (${d['wilayah'] ?? '-'})',
          statusText: posisiBelumAda
              ? 'Truk belum mengirim posisi GPS hari ini'
              : progressText,
        ),
      ),
    );
  }

  void _showInfoDialog(BuildContext context, String title, String message) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        ],
      ),
    );
  }
}

class StatisticsWidget extends StatelessWidget {
  final DashboardProvider provider;
  const StatisticsWidget({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _buildStatCard(
            'Total\nLaporan',
            provider.totalLaporan.toString(),
            Icons.assignment,
            Colors.blue,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            'Diproses',
            provider.laporanDiproses.toString(),
            Icons.sync,
            Colors.orange,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            'Selesai',
            provider.laporanSelesai.toString(),
            Icons.check_circle,
            Colors.green,
          ),
        ),
      ],
    );
  }

  Widget _buildStatCard(
    String title,
    String count,
    IconData icon,
    MaterialColor color,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, color: color.shade600, size: 26),
          const SizedBox(height: 8),
          Text(
            count,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
          ),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}

class RecentReportsWidget extends StatelessWidget {
  final List<dynamic> reports;
  const RecentReportsWidget({super.key, required this.reports});

  @override
  Widget build(BuildContext context) {
    if (reports.isEmpty)
      return const Center(child: Text("Belum ada laporan terbaru"));
    final recent = reports.take(3).toList();

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: recent.length,
      itemBuilder: (context, index) {
        final report = recent[index];
        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: ListTile(
            title: Text(
              report['description'] ?? 'Laporan',
              maxLines: 1,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                report['status'] ?? 'PENDING',
                style: TextStyle(
                  color: Colors.orange.shade700,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ==========================================
// 5. NOTIFICATION SCREEN (MENGGUNAKAN PROVIDER)
// ==========================================
class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});
  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<NotificationProvider>().fetchNotifications();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<NotificationProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Pemberitahuan',
          style: TextStyle(color: Colors.white),
        ),
        backgroundColor: const Color(0xFF2D7B3F),
      ),
      body: provider.isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF2D7B3F)),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(20),
              itemCount: provider.notifications.length,
              itemBuilder: (context, index) {
                final notif = provider.notifications[index];
                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: Colors.grey.shade200),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(16),
                    leading: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.info_rounded,
                        color: Color(0xFF2D7B3F),
                      ),
                    ),
                    title: Text(
                      notif['title'] ?? '',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        notif['message'] ?? '',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
