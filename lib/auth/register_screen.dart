import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:toba_bersih/core/constant.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  // 🔥 Kunci Global Form
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _passwordConfirmController =
      TextEditingController(); // 🔥 TAMBAHAN UNTUK KONFIRMASI PASSWORD
  final TextEditingController _addressController =
      TextEditingController(); // 🔥 TAMBAHAN UNTUK DETAIL ALAMAT
  final TextEditingController _phoneController =
      TextEditingController(); // 🔥 Nomor HP (opsional di backend)

  // 🔥 Jenis pelanggan (sinkron dengan daftar di web admin —
  // ManagedatapelangganMasyarakat.tsx -> JENIS_USAHA_OPTIONS)
  static const List<String> _jenisUsahaOptions = [
    'Rumah Tangga', 'Hotel Bintang 1', 'Hotel Bintang 2', 'Hotel Bintang 3',
    'Asrama', 'Kantor Pemerintah', 'Kantor Swasta', 'Restoran', 'Café',
    'Villa', 'Toko/Kedai', 'Kios Dagang', 'Pelabuhan', 'Sekolah',
    'Ruko', 'Rumah Makan', 'Panglong', 'Gereja', 'Perum Tentara',
  ];
  String? _selectedJenisUsaha;

  // ── 📍 Deteksi lokasi GPS presisi (bukan cuma pilih wilayah/kelurahan) ──
  // Dipakai supaya koordinat rumah pelanggan akurat untuk tracking truk,
  // dan supaya bisa divalidasi apakah titik GPS itu benar-benar berada
  // di dalam wilayah/kelurahan yang mereka pilih di dropdown.
  Position? _detectedPosition;
  bool _isDetectingLocation = false;
  String? _locationErrorText; // pesan error/peringatan lokasi (kalau ada)
  bool _locationMatchesWilayah = false; // hasil cek geofence ke backend

  bool _isLoading = false;
  bool _isPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;

  // 🔥 STATE UNTUK ZONASI WILAYAH
  List<dynamic> _wilayahList = [];
  String? _selectedWilayahId;
  bool _isLoadingWilayah = true;

  @override
  void initState() {
    super.initState();
    _fetchWilayah(); // Panggil data wilayah saat halaman dibuka
  }

  // 🔥 FUNGSI MENGAMBIL DATA WILAYAH DARI BACKEND
  //
  // CATATAN BUG YANG DIPERBAIKI:
  // Endpoint GET /api/wilayah/public di backend mengembalikan ARRAY JSON
  // MENTAH langsung (`res.json(formatted)`), BUKAN dibungkus
  // `{ success: true, data: [...] }`. Kode lama di sini melakukan
  // `data['success']` padahal `data` adalah List — itu langsung melempar
  // runtime error di Dart (List tidak punya operator[] dengan key String),
  // ketangkap diam-diam oleh `catch (e)`, sehingga `_wilayahList` SELALU
  // kosong dan `_isLoadingWilayah` jadi false tanpa daftar wilayah pernah
  // terisi. Efeknya: dropdown terlihat "tidak bisa diklik" — padahal
  // sebenarnya dropdown-nya kosong (nol item), bukan macet.
  //
  // Perbaikan: parse array-nya langsung, sambil tetap toleran kalau
  // suatu saat backend dibungkus objek (sama seperti yang sudah dilakukan
  // web admin lewat helper `extractWilayahList`).
  Future<void> _fetchWilayah() async {
    try {
      var url = Uri.parse(ApiConfig.wilayahPublic);
      var response = await http.get(url);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final List<dynamic> list = _extractWilayahList(decoded);

        if (mounted) {
          setState(() {
            _wilayahList = list;
            _isLoadingWilayah = false;
          });
        }

        if (list.isEmpty) {
          _showErrorSnackBar('Daftar wilayah masih kosong. Hubungi admin.');
        }
      } else {
        // 🔥 Sebelumnya tidak ada else di sini, jadi kalau status bukan 200,
        // _isLoadingWilayah tidak pernah di-set false → spinner loading
        // berputar selamanya (juga terlihat seperti "tidak bisa diklik").
        if (mounted) setState(() => _isLoadingWilayah = false);
        _showErrorSnackBar(
          'Gagal memuat daftar wilayah (kode ${response.statusCode}).',
        );
      }
    } catch (e) {
      debugPrint("Error fetching wilayah: $e");
      if (mounted) {
        setState(() {
          _isLoadingWilayah = false;
        });
        _showErrorSnackBar(
          'Gagal memuat daftar wilayah. Periksa koneksi Anda.',
        );
      }
    }
  }

  // Terima berbagai kemungkinan bentuk respons (array mentah ATAU dibungkus
  // objek dengan key data/items/result/wilayah) supaya tidak rapuh kalau
  // format backend berubah lagi di kemudian hari.
  List<dynamic> _extractWilayahList(dynamic decoded) {
    if (decoded is List) return decoded;
    if (decoded is Map) {
      for (final key in ['data', 'items', 'result', 'wilayah']) {
        final v = decoded[key];
        if (v is List) return v;
        if (v is Map && v['data'] is List) return v['data'];
      }
    }
    return [];
  }

  // 📍 Ambil koordinat GPS presisi perangkat, lalu cek apakah cocok
  // dengan wilayah yang sudah dipilih di dropdown (kalau sudah dipilih).
  Future<void> _detectLocation() async {
    setState(() {
      _isDetectingLocation = true;
      _locationErrorText = null;
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _isDetectingLocation = false;
          _locationErrorText =
              'Layanan lokasi (GPS) perangkat Anda sedang mati. Aktifkan dulu lalu coba lagi.';
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          _isDetectingLocation = false;
          _locationErrorText =
              'Izin lokasi ditolak. Aplikasi butuh lokasi Anda untuk mencocokkan alamat rumah dengan wilayah yang dipilih.';
        });
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      if (!mounted) return;
      setState(() => _detectedPosition = position);

      // Kalau wilayah sudah dipilih, langsung cocokkan ke backend
      if (_selectedWilayahId != null) {
        await _checkGeofence();
      } else {
        setState(() => _isDetectingLocation = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isDetectingLocation = false;
          _locationErrorText = 'Gagal mendeteksi lokasi: $e';
        });
      }
    }
  }

  // 📍 Cek ke backend (POST /api/wilayah/check-location) apakah titik
  // GPS yang terdeteksi berada di dalam radius wilayah yang dipilih.
  Future<void> _checkGeofence() async {
    if (_detectedPosition == null || _selectedWilayahId == null) return;

    setState(() => _isDetectingLocation = true);
    try {
      final response = await http.post(
        Uri.parse(ApiConfig.checkLocation),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'latitude': _detectedPosition!.latitude,
          'longitude': _detectedPosition!.longitude,
        }),
      );
      final data = jsonDecode(response.body);
      final List<dynamic> wilayahCocok = data['wilayah'] ?? [];

      final cocokDenganPilihan = wilayahCocok.any(
        (w) => w['id'].toString() == _selectedWilayahId,
      );

      if (mounted) {
        setState(() {
          _isDetectingLocation = false;
          _locationMatchesWilayah = cocokDenganPilihan;
          if (!cocokDenganPilihan) {
            final namaWilayahTerpilih = _wilayahList.firstWhere(
              (w) => w['id'].toString() == _selectedWilayahId,
              orElse: () => {'name': 'yang dipilih'},
            )['name'];
            final saran = wilayahCocok.isNotEmpty
                ? ' Lokasi Anda terdeteksi lebih dekat dengan wilayah "${wilayahCocok[0]['name']}".'
                : ' Lokasi Anda terdeteksi jauh dari semua wilayah terdaftar.';
            _locationErrorText =
                'Lokasi GPS Anda sepertinya tidak berada di wilayah "$namaWilayahTerpilih".$saran Periksa kembali dropdown wilayah, atau pastikan Anda mendaftar dari rumah Anda.';
          } else {
            _locationErrorText = null;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isDetectingLocation = false;
          // Jangan blok registrasi hanya karena gagal cek geofence
          // (mis. jaringan lambat) — validasi final tetap dilakukan
          // ulang secara otentik oleh backend saat submit.
          _locationErrorText = null;
        });
      }
    }
  }

  Future<void> _register() async {
    // Jalankan validasi secara real-time
    if (!_formKey.currentState!.validate()) {
      _showErrorSnackBar('Mohon perbaiki data yang masih merah.');
      return;
    }

    // 📍 Lokasi GPS wajib terdeteksi dulu — backend menolak tanpa ini,
    // dan tanpa titik presisi ini truk tidak bisa dilacak sampai ke
    // rumah pelanggan.
    if (_detectedPosition == null) {
      _showErrorSnackBar('Deteksi lokasi Anda terlebih dahulu sebelum mendaftar.');
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      var url = Uri.parse(ApiConfig.register);
      var response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'fullName': _nameController.text.trim(),
          'email': _emailController.text.trim(),
          'password': _passwordController.text.trim(),
          'passwordConfirm': _passwordConfirmController.text
              .trim(), // 🔥 Sesuai dengan controller backend
          'phoneNumber': _phoneController.text.trim().isEmpty
              ? null
              : _phoneController.text.trim(),
          // 🔥 FIX: backend authController.ts membaca `alamat`, bukan
          // `address` — sebelumnya field ini tidak pernah sampai ke
          // backend sehingga selalu muncul "Alamat harus diisi".
          'alamat': _addressController.text.trim(),
          // 🔥 FIX: backend membaca `locationId`, bukan `wilayahId`.
          'locationId': _selectedWilayahId,
          // 🔥 FIX: backend WAJIB menerima `jenisUsaha` untuk membuat
          // baris Pelanggan — sebelumnya field ini tidak pernah dikirim
          // sama sekali dari form.
          'jenisUsaha': _selectedJenisUsaha,
          // 📍 Koordinat GPS presisi rumah pelanggan (lihat _detectLocation)
          'latitude': _detectedPosition!.latitude,
          'longitude': _detectedPosition!.longitude,
        }),
      );

      var data = jsonDecode(response.body);

      if (response.statusCode == 201 && data['success'] == true) {
        if (mounted) {
          _showSuccessSnackBar(data['message'] ?? 'Pendaftaran Berhasil!');
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) Navigator.pop(context); // Kembali ke halaman Login
          });
        }
      } else {
        if (mounted) _showErrorSnackBar(data['message'] ?? 'Gagal mendaftar');
      }
    } catch (e) {
      if (mounted)
        _showErrorSnackBar('Terjadi kesalahan jaringan. Coba lagi nanti.');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        backgroundColor: Colors.green.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        backgroundColor: Colors.red.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _passwordConfirmController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.green.shade700),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 32.0,
              vertical: 10.0,
            ),
            physics: const BouncingScrollPhysics(),
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 60,
                        color: Colors.green.shade600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Buat Akun Baru',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: Colors.black87,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Mari bergabung untuk Toba yang lebih bersih.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 32),

                  // ======================= INPUT NAMA =======================
                  Text(
                    'Nama Lengkap',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _nameController,
                    keyboardType: TextInputType.name,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty)
                        return 'Nama wajib diisi';
                      if (value.trim().length < 3)
                        return 'Nama minimal 3 karakter';
                      return null;
                    },
                    decoration: _inputDecoration(
                      hint: 'John Doe',
                      icon: Icons.person_outline_rounded,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ======================= INPUT EMAIL =======================
                  Text(
                    'Email Aktif',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty)
                        return 'Email wajib diisi';
                      if (!RegExp(
                        r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                      ).hasMatch(value)) {
                        return 'Format email tidak valid';
                      }
                      return null;
                    },
                    decoration: _inputDecoration(
                      hint: 'contoh@gmail.com',
                      icon: Icons.email_outlined,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ======================= DROPDOWN ZONASI =======================
                  Text(
                    'Wilayah / Kelurahan Anda',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Builder(
                    builder: (context) {
                      if (_isLoadingWilayah) {
                        return const Center(
                          child: CircularProgressIndicator(color: Colors.green),
                        );
                      }

                      // Hanya tampilkan wilayah yang aktif (isActive == true).
                      // Kalau field isActive tidak ada/null, tetap tampilkan
                      // (fail-open) supaya tidak tiba-tiba menghilang gara-gara
                      // data lama yang belum punya field ini.
                      final aktifList = _wilayahList
                          .where((w) => w is Map && w['isActive'] != false)
                          .toList();

                      if (aktifList.isEmpty) {
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.red.shade100),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Daftar wilayah belum tersedia atau gagal dimuat.',
                                style: TextStyle(
                                  color: Colors.red.shade700,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: () {
                                  setState(() => _isLoadingWilayah = true);
                                  _fetchWilayah();
                                },
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 18,
                                ),
                                label: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        );
                      }

                      return DropdownButtonFormField<String>(
                        value: _selectedWilayahId,
                        isExpanded: true,
                        icon: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: Colors.green.shade700,
                        ),
                        validator: (value) => value == null
                            ? 'Pilih domisili Anda terlebih dahulu'
                            : null,
                        decoration: _inputDecoration(
                          hint: 'Pilih lokasi...',
                          icon: Icons.map_outlined,
                        ),
                        items: aktifList.map((wilayah) {
                          return DropdownMenuItem<String>(
                            value: wilayah['id'].toString(),
                            child: Text(
                              (wilayah['name'] ?? 'Tanpa nama').toString(),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (value) {
                          setState(() {
                            _selectedWilayahId = value;
                          });
                          // Kalau lokasi sudah terdeteksi, cocokkan ulang
                          // dengan wilayah baru yang dipilih.
                          if (_detectedPosition != null) {
                            _checkGeofence();
                          }
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 20),

                  // ======================= 📍 DETEKSI LOKASI GPS =======================
                  Text(
                    'Lokasi Anda',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildLocationCard(),
                  const SizedBox(height: 20),

                  // ======================= INPUT DETAIL ALAMAT =======================
                  Text(
                    'Detail Alamat Rumah',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _addressController,
                    keyboardType: TextInputType.streetAddress,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty)
                        return 'Alamat detail wajib diisi';
                      return null;
                    },
                    decoration: _inputDecoration(
                      hint: 'Jl. Contoh No. 12, RT/RW...',
                      icon: Icons.home_outlined,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ======================= INPUT NOMOR HP (opsional) =======================
                  Text(
                    'Nomor HP (opsional)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                    decoration: _inputDecoration(
                      hint: '08xxxxxxxxxx',
                      icon: Icons.phone_outlined,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ======================= DROPDOWN JENIS PELANGGAN =======================
                  // 🔥 WAJIB diisi — backend menolak registrasi tanpa ini
                  // (dipakai juga sebagai kategori di tabel Data Pelanggan
                  // web admin).
                  Text(
                    'Jenis Pelanggan',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedJenisUsaha,
                    isExpanded: true,
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: Colors.green.shade700,
                    ),
                    validator: (value) => value == null
                        ? 'Pilih jenis pelanggan terlebih dahulu'
                        : null,
                    decoration: _inputDecoration(
                      hint: 'Pilih jenis pelanggan...',
                      icon: Icons.category_outlined,
                    ),
                    items: _jenisUsahaOptions.map((jenis) {
                      return DropdownMenuItem<String>(
                        value: jenis,
                        child: Text(
                          jenis,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      setState(() {
                        _selectedJenisUsaha = value;
                      });
                    },
                  ),
                  const SizedBox(height: 20),

                  // ======================= INPUT PASSWORD =======================
                  Text(
                    'Buat Password',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: !_isPasswordVisible,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                    validator: (value) {
                      if (value == null || value.isEmpty)
                        return 'Password wajib diisi';
                      if (value.length < 8)
                        return 'Password minimal 8 karakter';
                      return null;
                    },
                    decoration:
                        _inputDecoration(
                          hint: 'Minimal 8 karakter',
                          icon: Icons.lock_outline_rounded,
                        ).copyWith(
                          suffixIcon: IconButton(
                            icon: Icon(
                              _isPasswordVisible
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_off_rounded,
                              color: Colors.grey.shade500,
                            ),
                            onPressed: () => setState(
                              () => _isPasswordVisible = !_isPasswordVisible,
                            ),
                          ),
                        ),
                  ),
                  const SizedBox(height: 20),

                  // ======================= KONFIRMASI PASSWORD =======================
                  Text(
                    'Konfirmasi Password',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _passwordConfirmController,
                    obscureText: !_isConfirmPasswordVisible,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                    validator: (value) {
                      if (value == null || value.isEmpty)
                        return 'Konfirmasi password wajib diisi';
                      if (value != _passwordController.text)
                        return 'Password tidak cocok';
                      return null;
                    },
                    decoration:
                        _inputDecoration(
                          hint: 'Ulangi password di atas',
                          icon: Icons.lock_outline_rounded,
                        ).copyWith(
                          suffixIcon: IconButton(
                            icon: Icon(
                              _isConfirmPasswordVisible
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_off_rounded,
                              color: Colors.grey.shade500,
                            ),
                            onPressed: () => setState(
                              () => _isConfirmPasswordVisible =
                                  !_isConfirmPasswordVisible,
                            ),
                          ),
                        ),
                  ),
                  const SizedBox(height: 40),

                  // ======================= TOMBOL REGISTER =======================
                  Container(
                    height: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.green.withOpacity(0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade600,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: _isLoading ? null : _register,
                      child: _isLoading
                          ? const SizedBox(
                              height: 24,
                              width: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 3,
                              ),
                            )
                          : const Text(
                              'Daftar Sekarang',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 0.5,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 24),
                  Text(
                    'Dengan mendaftar, Anda menyetujui Syarat & Ketentuan dari Toba Bersih.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 📍 Kartu deteksi lokasi GPS — mirip kartu "LOKASI ANDA" di halaman lain.
  Widget _buildLocationCard() {
    final bool sudahDeteksi = _detectedPosition != null;
    final bool adaMasalah = _locationErrorText != null;

    final Color accentColor = adaMasalah
        ? Colors.orange.shade700
        : (sudahDeteksi ? Colors.green.shade600 : Colors.grey.shade500);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: adaMasalah
            ? Colors.orange.shade50
            : (sudahDeteksi ? Colors.green.shade50 : Colors.grey.shade50),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: adaMasalah
              ? Colors.orange.shade200
              : (sudahDeteksi ? Colors.green.shade200 : Colors.grey.shade200),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.location_on_rounded, size: 16, color: Colors.pink.shade400),
              const SizedBox(width: 6),
              Text(
                'LOKASI ANDA',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_isDetectingLocation)
            Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.green.shade600),
                ),
                const SizedBox(width: 12),
                const Text('Mendeteksi lokasi...', style: TextStyle(fontWeight: FontWeight.w600)),
              ],
            )
          else if (sudahDeteksi)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  adaMasalah ? Icons.warning_rounded : Icons.check_circle_rounded,
                  color: accentColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        adaMasalah ? 'Lokasi tidak sesuai wilayah' : 'Lokasi berhasil terdeteksi',
                        style: TextStyle(fontWeight: FontWeight.w800, color: accentColor),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_detectedPosition!.latitude.toStringAsFixed(6)}, ${_detectedPosition!.longitude.toStringAsFixed(6)}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          color: Colors.grey.shade600,
                          fontSize: 13,
                        ),
                      ),
                      if (adaMasalah) ...[
                        const SizedBox(height: 8),
                        Text(
                          _locationErrorText!,
                          style: TextStyle(fontSize: 12, color: Colors.orange.shade900, height: 1.4),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            )
          else
            Text(
              adaMasalah
                  ? _locationErrorText!
                  : 'Lokasi rumah Anda dibutuhkan agar truk sampah bisa melacak alamat Anda dengan tepat.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.green.shade700,
                side: BorderSide(color: Colors.green.shade300),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _isDetectingLocation ? null : _detectLocation,
              icon: Icon(sudahDeteksi ? Icons.refresh_rounded : Icons.my_location_rounded, size: 18),
              label: Text(
                sudahDeteksi ? 'Deteksi Ulang' : 'Deteksi Lokasi Saya',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 🔥 Helper untuk merapikan desain input
  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.grey.shade400),
      filled: true,
      fillColor: Colors.grey.shade50,
      prefixIcon: Icon(icon, color: Colors.green.shade600),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.green.shade500, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.red.shade300, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.red.shade600, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 18),
    );
  }
}
