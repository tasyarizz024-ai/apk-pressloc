import 'dart:async';
import 'dart:convert';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String supabaseUrl = 'https://wcttrfsuxyqtaawsviqh.supabase.co';
const String supabasePublishableKey =
    'sb_publishable_D51uwUaieezNJ_sbeAv22g_12uz0iMB';

const double schoolLat = -5.3687;
const double schoolLng = 105.2247;
const String defaultSchoolName = 'Nama Sekolah';
const Duration supabaseRequestTimeout = Duration(seconds: 20);

class GeofenceSettings {
  const GeofenceSettings({
    this.latitude = schoolLat,
    this.longitude = schoolLng,
    this.radiusMeters = 500,
    this.schoolName = defaultSchoolName,
  });

  final double latitude;
  final double longitude;
  final int radiusMeters;
  final String schoolName;

  static Future<GeofenceSettings> load() async {
    if (supabaseInitialized) {
      try {
        final row = await supabase
            .from('school_settings')
            .select('latitude, longitude, radius_meters, school_name')
            .eq('id', 1)
            .maybeSingle()
            .timeout(supabaseRequestTimeout);
        if (row != null) {
          final settings = GeofenceSettings.fromRow(row);
          await settings.cacheLocally();
          return settings;
        }
        debugPrint('school_settings belum memiliki baris konfigurasi id=1.');
      } catch (error) {
        debugPrint('Gagal memuat school_settings dari Supabase: $error');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    return GeofenceSettings(
      latitude: prefs.getDouble('presloc_school_latitude') ?? schoolLat,
      longitude: prefs.getDouble('presloc_school_longitude') ?? schoolLng,
      radiusMeters: prefs.getInt('presloc_school_radius') ?? 500,
      schoolName: prefs.getString('presloc_school_name') ?? defaultSchoolName,
    );
  }

  factory GeofenceSettings.fromRow(Map<String, dynamic> row) {
    return GeofenceSettings(
      latitude: (row['latitude'] as num).toDouble(),
      longitude: (row['longitude'] as num).toDouble(),
      radiusMeters: (row['radius_meters'] as num).toInt(),
      schoolName: (row['school_name'] as String?)?.trim().isNotEmpty == true
          ? (row['school_name'] as String).trim()
          : defaultSchoolName,
    );
  }

  Future<void> save({
    required String identity,
    required String password,
  }) async {
    await supabase.rpc(
      'update_school_settings',
      params: {
        'p_identity': identity,
        'p_password': password,
        'p_latitude': latitude,
        'p_longitude': longitude,
        'p_radius_meters': radiusMeters,
        'p_school_name': schoolName,
      },
    ).timeout(supabaseRequestTimeout);
    await cacheLocally();
  }

  Future<void> cacheLocally() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('presloc_school_latitude', latitude);
    await prefs.setDouble('presloc_school_longitude', longitude);
    await prefs.setInt('presloc_school_radius', radiusMeters);
    await prefs.setString('presloc_school_name', schoolName);
  }
}

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> initNotificationService() async {
  if (kIsWeb) return;
  try {
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);
    await flutterLocalNotificationsPlugin.initialize(initSettings);

    final androidPlugin =
        flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
  } catch (_) {}
}

Future<void> showLocalNotification({
  required int id,
  required String title,
  required String body,
}) async {
  if (kIsWeb) return;
  try {
    const androidDetails = AndroidNotificationDetails(
      'presloc_alert_channel',
      'Peringatan Presloc',
      channelDescription:
          'Notifikasi peringatan siswa keluar radius atau tidak terpantau',
      importance: Importance.max,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );
    const notificationDetails = NotificationDetails(android: androidDetails);
    await flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      notificationDetails,
    );
  } catch (_) {}
}

Future<void> cancelLocalNotification({required int id}) async {
  if (kIsWeb) return;
  try {
    await flutterLocalNotificationsPlugin.cancel(id);
  } catch (error) {
    debugPrint('Gagal menghapus notifikasi lokal: $error');
  }
}

bool hasCheckedOutToday(Map<String, dynamic> attendance) =>
    (attendance['jam_pulang'] as String?)?.isNotEmpty == true;

bool isTrackingAttendanceToday(Map<String, dynamic> attendance) =>
    (attendance['jam_masuk'] as String?)?.isNotEmpty == true &&
    !hasCheckedOutToday(attendance);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initNotificationService();
  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );
  supabaseInitialized = true;
  runApp(const PreslocApp());
}

SupabaseClient get supabase => Supabase.instance.client;
bool supabaseInitialized = false;

class PreslocSession {
  static String identity = '';
  static String password = '';
  static final ValueNotifier<ProfileDetails> profile =
      ValueNotifier(const ProfileDetails());

  static bool get isActive => identity.isNotEmpty && password.isNotEmpty;

  static Map<String, dynamic> get credentials => {
        'p_identity': identity,
        'p_password': password,
      };

  static void start(String accountIdentity, String accountPassword) {
    identity = accountIdentity;
    password = accountPassword;
  }

  static void updatePassword(String newPassword) {
    password = newPassword;
  }

  static void updateProfile({String? name, String? image}) {
    profile.value = ProfileDetails(
      name: name ?? profile.value.name,
      image: image ?? profile.value.image,
    );
  }

  static void clear() {
    identity = '';
    password = '';
    profile.value = const ProfileDetails();
  }
}

class ProfileDetails {
  const ProfileDetails({this.name = '', this.image = ''});

  final String name;
  final String image;
}

Future<dynamic> fetchGuruData(
  String kind, {
  DateTime? startDate,
  DateTime? endDate,
  String? studentNis,
}) {
  final params = <String, dynamic>{
    ...PreslocSession.credentials,
    'p_kind': kind,
  };
  if (startDate != null) {
    params['p_start_date'] = _formatDate(startDate);
  }
  if (endDate != null) {
    params['p_end_date'] = _formatDate(endDate);
  }
  if (studentNis != null) params['p_student_nis'] = studentNis;
  return supabase
      .rpc('presloc_guru_data', params: params)
      .timeout(supabaseRequestTimeout);
}

Future<dynamic> runGuruAction(
  String action, {
  String? studentId,
  String? nama,
  String? nis,
  String? kelas,
  String? mode,
  String? attendanceTime,
  String? attendanceDate,
  String? qrToken,
  List<Map<String, String>>? rows,
}) {
  final params = <String, dynamic>{
    ...PreslocSession.credentials,
    'p_action': action,
  };
  if (studentId != null) params['p_student_id'] = studentId;
  if (nama != null) params['p_nama'] = nama;
  if (nis != null) params['p_nis'] = nis;
  if (kelas != null) params['p_kelas'] = kelas;
  if (mode != null) params['p_mode'] = mode;
  if (attendanceTime != null) {
    params['p_attendance_time'] = attendanceTime;
  }
  if (attendanceDate != null) {
    params['p_attendance_date'] = attendanceDate;
  }
  if (qrToken != null) params['p_qr_token'] = qrToken;
  if (rows != null) params['p_rows'] = rows;
  return supabase
      .rpc('presloc_guru_action', params: params)
      .timeout(supabaseRequestTimeout);
}

Future<dynamic> fetchStudentData(String kind) {
  final params = <String, dynamic>{
    ...PreslocSession.credentials,
    'p_kind': kind,
  };
  if (kind == 'today') params['p_attendance_date'] = todayIsoDate();
  return supabase
      .rpc(
        'presloc_student_data',
        params: params,
      )
      .timeout(supabaseRequestTimeout);
}

String? extractQrToken(String payload) {
  final parts = payload.split('|');
  if (parts.length != 2 ||
      parts[0] != 'PRESLOC' ||
      !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(parts[1])) {
    return null;
  }
  return parts[1];
}

String _formatDate(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String todayIsoDate() {
  final now = DateTime.now();
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return '${now.year}-$m-$d';
}

class AppColors {
  static const maroon = Color(0xFF7D1424);
  static const maroonLight = Color(0xFF9A1F30);
  static const maroonSoft = Color(0xFFFDF2F4);
  static const bg = Color(0xFFF7F8FA);
  static const border = Color(0xFFE9EBEE);
  static const textDark = Color(0xFF1F2329);
  static const textMuted = Color(0xFF7A7F89);
  static const green = Color(0xFF1F9D68);
  static const greenSoft = Color(0xFFEAF7F0);
  static const red = Color(0xFFC62839);
  static const redSoft = Color(0xFFFFECEE);
  static const amber = Color(0xFFD98218);
  static const amberSoft = Color(0xFFFFF6E6);
}

class PreslocApp extends StatefulWidget {
  const PreslocApp({super.key});

  @override
  State<PreslocApp> createState() => _PreslocAppState();
}

class _PreslocAppState extends State<PreslocApp> {
  Widget home =
      const Scaffold(body: Center(child: CircularProgressIndicator()));

  @override
  void initState() {
    super.initState();
    _loadSession();
  }

  Future<void> _loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    final role = prefs.getString('presloc_role');
    if (!PreslocSession.isActive) {
      await prefs.remove('presloc_role');
      if (!mounted) return;
      setState(() => home = const LoginScreen());
      return;
    }
    if (!mounted) return;
    setState(() {
      home = role == 'Guru BK'
          ? const GuruShell()
          : role == 'Siswa'
              ? const StudentShell()
              : const LoginScreen();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'PRESLOC',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.maroon),
        fontFamily: 'Plus Jakarta Sans',
      ),
      home: home,
    );
  }
}

// ============================================================================
// 1. LOGIN SCREEN
// ============================================================================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  String schoolName = defaultSchoolName;
  bool obscurePassword = true;
  bool loading = false;
  final TextEditingController identityController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  StreamSubscription? _settingsSub;

  int failedAttempts = 0;
  int lockoutSecondsRemaining = 0;
  Timer? lockoutTimer;

  @override
  void initState() {
    super.initState();
    _checkLockoutStatus();
    _loadSchoolName();
    _subscribeToSchoolName();
  }

  Future<void> _loadSchoolName() async {
    final settings = await GeofenceSettings.load();
    if (mounted) setState(() => schoolName = settings.schoolName);
  }

  void _subscribeToSchoolName() {
    if (!supabaseInitialized) return;
    try {
      _settingsSub = supabase
          .from('school_settings')
          .stream(primaryKey: ['id'])
          .eq('id', 1)
          .listen(
            (rows) {
              if (rows.isEmpty || !mounted) return;
              setState(() {
                schoolName = GeofenceSettings.fromRow(rows.first).schoolName;
              });
            },
            onError: (Object error, StackTrace stackTrace) {
              debugPrint('Realtime nama sekolah gagal: $error');
            },
          );
    } catch (error) {
      debugPrint('Tidak dapat berlangganan nama sekolah: $error');
    }
  }

  Future<void> _checkLockoutStatus() async {
    final prefs = await SharedPreferences.getInstance();
    failedAttempts = prefs.getInt('presloc_failed_attempts') ?? 0;
    final lockoutUntilMillis = prefs.getInt('presloc_lockout_until') ?? 0;
    final nowMillis = DateTime.now().millisecondsSinceEpoch;

    if (lockoutUntilMillis > nowMillis) {
      final remaining = ((lockoutUntilMillis - nowMillis) / 1000).ceil();
      setState(() => lockoutSecondsRemaining = remaining);
      _startLockoutCountdown();
    } else {
      if (lockoutUntilMillis > 0) {
        await prefs.remove('presloc_lockout_until');
        await prefs.remove('presloc_failed_attempts');
        setState(() {
          failedAttempts = 0;
          lockoutSecondsRemaining = 0;
        });
      }
    }
  }

  void _startLockoutCountdown() {
    lockoutTimer?.cancel();
    lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (lockoutSecondsRemaining <= 1) {
        timer.cancel();
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('presloc_lockout_until');
        await prefs.remove('presloc_failed_attempts');
        setState(() {
          lockoutSecondsRemaining = 0;
          failedAttempts = 0;
        });
      } else {
        setState(() => lockoutSecondsRemaining--);
      }
    });
  }

  @override
  void dispose() {
    lockoutTimer?.cancel();
    _settingsSub?.cancel();
    identityController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (lockoutSecondsRemaining > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.red,
          content: Text(
            'Akun terkunci sementara karena salah 5x. Harap tunggu $lockoutSecondsRemaining detik lagi.',
          ),
        ),
      );
      return;
    }

    final identity = identityController.text.trim();
    final password = passwordController.text;

    if (identity.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email/NIS dan kata sandi wajib diisi')),
      );
      return;
    }

    setState(() => loading = true);
    String? detectedRole;
    String userId = '';
    String nama = '';
    String kelas = '';
    String profileImage = '';
    Object? loginError;

    try {
      final result = await supabase.rpc(
        'login_presloc',
        params: {
          'p_identity': identity,
          'p_password': password,
        },
      ).timeout(supabaseRequestTimeout);
      if (result != null && result is! Map) {
        throw const FormatException(
          'Respons login dari server tidak sesuai format.',
        );
      }
      if (result is Map) {
        final user = Map<String, dynamic>.from(result);
        final accountRole = user['role'] as String?;
        if (accountRole == 'Siswa' || accountRole == 'Guru BK') {
          detectedRole = accountRole;
        }
        userId = user['id'] as String? ?? '';
        nama = user['nama'] as String? ?? '';
        kelas = user['kelas'] as String? ?? '';
        profileImage = user['profile_image'] as String? ?? '';
      }
    } catch (e) {
      loginError = e;
    }

    if (!mounted) return;
    setState(() => loading = false);
    if (loginError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.red,
          content:
              Text('Tidak dapat menghubungi server. Coba lagi. ($loginError)'),
        ),
      );
      return;
    }

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final prefs = await SharedPreferences.getInstance();

    if (detectedRole == null) {
      failedAttempts++;
      await prefs.setInt('presloc_failed_attempts', failedAttempts);

      if (failedAttempts >= 5) {
        // Kunci selama 60 detik
        const lockDuration = 60;
        final lockoutUntil =
            DateTime.now().add(const Duration(seconds: lockDuration));
        await prefs.setInt(
            'presloc_lockout_until', lockoutUntil.millisecondsSinceEpoch);
        if (!mounted) return;
        setState(() => lockoutSecondsRemaining = lockDuration);
        _startLockoutCountdown();

        messenger.showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.red,
            content: Text(
              'Terlalu banyak percobaan gagal (5x)! Akses login dikunci selama 60 detik.',
            ),
          ),
        );
      } else {
        final sisa = 5 - failedAttempts;
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: AppColors.red,
            content: Text(
              'Identitas atau kata sandi tidak valid. Sisa percobaan: $sisa kali.',
            ),
          ),
        );
      }
      return;
    }

    // Login sukses: reset failed attempts
    await prefs.remove('presloc_failed_attempts');
    await prefs.remove('presloc_lockout_until');
    setState(() => failedAttempts = 0);

    await prefs.setString('presloc_role', detectedRole);
    await prefs.setString('presloc_identity', identity);
    await prefs.setString('presloc_user_id', userId);
    await prefs.setString('presloc_nama', nama);
    await prefs.setString('presloc_kelas', kelas);
    if (profileImage.isEmpty) {
      await prefs.remove('presloc_profile_image');
    } else {
      await prefs.setString('presloc_profile_image', profileImage);
    }
    PreslocSession.start(identity, password);
    PreslocSession.updateProfile(name: nama, image: profileImage);

    // Cek jika password masih bawaan / root default
    final isDefaultPassword = (password == '123456' || password == 'root');
    final hasChanged = prefs.getBool('presloc_pw_changed_$identity') ?? false;

    if (!mounted) return;
    if (isDefaultPassword && !hasChanged && detectedRole == 'Siswa') {
      _showMandatoryChangePasswordDialog(
        identity: identity,
        currentPassword: password,
        destinationRole: detectedRole,
      );
      return;
    }

    final destination =
        detectedRole == 'Guru BK' ? const GuruShell() : const StudentShell();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => destination),
    );
  }

  void _showMandatoryChangePasswordDialog({
    required String identity,
    required String currentPassword,
    required String destinationRole,
  }) {
    final newPwController = TextEditingController();
    final confirmPwController = TextEditingController();
    bool saving = false;
    String? errorText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.lock_reset_rounded, color: AppColors.maroon),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Wajib Ganti Kata Sandi',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Demi keamanan akun Anda, ganti kata sandi bawaan (default) sebelum melanjutkan masuk ke aplikasi.',
                    style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: newPwController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Kata Sandi Baru',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.key_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmPwController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Konfirmasi Kata Sandi Baru',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorText!,
                      style: const TextStyle(
                        color: AppColors.red,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.maroon,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final np = newPwController.text.trim();
                        final cp = confirmPwController.text.trim();
                        if (np.length < 6) {
                          setDlgState(() =>
                              errorText = 'Kata sandi minimal 6 karakter.');
                          return;
                        }
                        if (np == '123456' || np == 'root') {
                          setDlgState(() => errorText =
                              'Jangan gunakan kata sandi bawaan lagi.');
                          return;
                        }
                        if (np != cp) {
                          setDlgState(() =>
                              errorText = 'Konfirmasi kata sandi tidak cocok.');
                          return;
                        }

                        setDlgState(() => saving = true);
                        try {
                          await supabase.rpc(
                            'update_user_profile',
                            params: {
                              'p_identity': identity,
                              'p_current_password': currentPassword,
                              'p_new_password': np,
                              'p_profile_image': null,
                            },
                          ).timeout(supabaseRequestTimeout);
                          PreslocSession.updatePassword(np);
                          final p = await SharedPreferences.getInstance();
                          await p.setBool('presloc_pw_changed_$identity', true);
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => destinationRole == 'Guru BK'
                                  ? const GuruShell()
                                  : const StudentShell(),
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: AppColors.green,
                              content: Text(
                                  'Kata sandi berhasil diperbarui! Selamat datang.'),
                            ),
                          );
                        } catch (e) {
                          setDlgState(() {
                            saving = false;
                            errorText = 'Gagal menyimpan: $e';
                          });
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Simpan & Masuk'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Header melengkung maroon
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.of(context).padding.top + 16,
                20,
                24,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.maroonLight, AppColors.maroon],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.all(5),
                    child: Image.asset(
                      'design-ui/logo_perisai_sekolah/screen.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Absensi & Lokasi Siswa',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          schoolName,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
              child: SizedBox(
                height: 220,
                child: Image.asset(
                  'design-ui/flat_modern_vector_illustration_of_three_friendly_indonesian_high_school/screen.png',
                  fit: BoxFit.contain,
                  semanticLabel: 'Ilustrasi siswa melakukan presensi QR',
                ),
              ),
            ),

            // Card Form Login
            Padding(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Masuk ke Sistem',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textDark,
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'Silakan masukkan kredensial akun Anda',
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            color: AppColors.maroonSoft,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.verified_user_outlined,
                            color: AppColors.maroon,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const _FieldLabel('Email / NIS'),
                    const SizedBox(height: 6),
                    _InputField(
                      hint: 'Nomor Induk Siswa atau Email Pegawai',
                      icon: Icons.person_outline_rounded,
                      controller: identityController,
                    ),
                    const SizedBox(height: 14),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _FieldLabel('Kata Sandi'),
                        Text(
                          'Peran dikenali otomatis',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _InputField(
                      hint: 'Masukkan kata sandi akun',
                      icon: Icons.lock_outline_rounded,
                      obscure: obscurePassword,
                      controller: passwordController,
                      suffix: IconButton(
                        onPressed: () =>
                            setState(() => obscurePassword = !obscurePassword),
                        icon: Icon(
                          obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (lockoutSecondsRemaining > 0)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.redSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: AppColors.red.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.timer_outlined,
                                color: AppColors.red, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Akses terkunci sementara. Coba lagi dalam $lockoutSecondsRemaining detik.',
                                style: const TextStyle(
                                  color: AppColors.red,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton(
                        onPressed: (loading || lockoutSecondsRemaining > 0)
                            ? null
                            : login,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.maroon,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'MASUK',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                            SizedBox(width: 8),
                            Icon(Icons.arrow_forward_rounded, size: 19),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.maroonSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            color: AppColors.maroon,
                            size: 18,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Jenis akun ditentukan otomatis saat Anda masuk.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                children: [
                  const Text(
                    'PORTAL TERPADU PRESENSI PRESISI',
                    style: TextStyle(
                      color: Color(0xFF9EA3AE),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$schoolName • PRESLOC v1.0',
                    style: const TextStyle(
                      color: Color(0xFFB3B7C0),
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: Color(0xFF4E535C),
      ),
    );
  }
}

class _InputField extends StatelessWidget {
  const _InputField({
    required this.hint,
    required this.icon,
    this.obscure = false,
    this.suffix,
    this.controller,
  });

  final String hint;
  final IconData icon;
  final bool obscure;
  final Widget? suffix;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFFB1B4BA), fontSize: 13),
        prefixIcon: Icon(icon, color: AppColors.maroon, size: 20),
        suffixIcon: suffix,
        filled: true,
        fillColor: const Color(0xFFF5F6F8),
        contentPadding: const EdgeInsets.symmetric(vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.maroon, width: 1.4),
        ),
      ),
    );
  }
}

// ============================================================================
// 2. STUDENT SHELL & BERANDA SISWA
// ============================================================================
class StudentShell extends StatefulWidget {
  const StudentShell({super.key});

  @override
  State<StudentShell> createState() => _StudentShellState();
}

class _StudentShellState extends State<StudentShell> {
  int index = 0;

  Future<void> logout() async {
    PreslocSession.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('presloc_role');
    await prefs.remove('presloc_identity');
    await prefs.remove('presloc_user_id');
    await prefs.remove('presloc_nama');
    await prefs.remove('presloc_kelas');
    await prefs.remove('presloc_profile_image');
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      StudentHomePage(
        onLogout: logout,
      ),
      const StudentAttendancePage(),
      ProfilePage(onLogout: logout, role: 'Siswa'),
    ];
    return Scaffold(
      body: pages[index],
      bottomNavigationBar: _BottomBar(
        index: index,
        labels: const ['Beranda', 'Presensi Saya', 'Profil'],
        icons: const [
          Icons.analytics_outlined,
          Icons.assignment_ind_outlined,
          Icons.person_outline_rounded,
        ],
        onTap: (value) => setState(() => index = value),
      ),
    );
  }
}

class StudentAttendancePage extends StatefulWidget {
  const StudentAttendancePage({super.key});

  @override
  State<StudentAttendancePage> createState() => _StudentAttendancePageState();
}

class _StudentAttendancePageState extends State<StudentAttendancePage> {
  List<Map<String, dynamic>> records = [];
  bool loading = true;
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    _loadAttendance();
  }

  Future<void> _loadAttendance({bool showLoading = false}) async {
    if (showLoading && mounted) {
      setState(() {
        loading = true;
        errorMessage = null;
      });
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final studentId = prefs.getString('presloc_user_id') ?? '';
      if (studentId.isEmpty) {
        if (!mounted) return;
        setState(() => loading = false);
        return;
      }

      if (!PreslocSession.isActive) {
        throw StateError(
            'Silakan masuk kembali untuk memuat riwayat presensi.');
      }
      final result = await fetchStudentData('history');
      if (!mounted) return;
      setState(() {
        records = List<Map<String, dynamic>>.from(result);
        loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        errorMessage = 'Riwayat presensi gagal dimuat: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: _TopHeader(
              subtitle: 'RIWAYAT PRIBADI',
              title: 'Presensi Saya',
              initials: 'PS',
            ),
          ),
          if (loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (errorMessage != null)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(errorMessage!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => _loadAttendance(showLoading: true),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Coba lagi'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (records.isEmpty)
            const Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Belum ada riwayat presensi untuk akun ini.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                itemCount: records.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final record = records[index];
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: AppColors.maroonSoft,
                          child: Icon(
                            Icons.event_available_rounded,
                            color: AppColors.maroon,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                record['tanggal'] as String? ?? '-',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Masuk ${record['jam_masuk'] ?? '--:--'}'
                                '  •  Pulang ${record['jam_pulang'] ?? '--:--'}',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class StudentHomePage extends StatefulWidget {
  const StudentHomePage({
    super.key,
    required this.onLogout,
  });

  final VoidCallback onLogout;

  @override
  State<StudentHomePage> createState() => _StudentHomePageState();
}

class _StudentHomePageState extends State<StudentHomePage> {
  String qrData = '';
  String studentId = '';
  String studentName = '';
  String studentNis = '';
  String studentKelas = '';
  String studentProfileImage = '';
  int secondsRemaining = 180;
  bool _qrTokenRefreshing = false;
  String? qrTokenError;
  Timer? _timer;
  Timer? _gpsTimer;
  StreamSubscription<Position>? _positionStreamSub;
  bool isTrackingActive = false;
  bool? isInsideSchool;
  String jamMasuk = '--:--';
  String jamPulang = '--:--';
  int? lastDistance;
  String lastUpdateLabel = 'Menunggu aktivasi Guru BK';
  Timer? _attendanceRefreshTimer;

  @override
  void initState() {
    super.initState();
    PreslocSession.profile.addListener(_handleProfileChange);
    _initStudentData();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      var shouldRefreshQr = false;
      setState(() {
        if (studentNis.isEmpty) {
          return;
        } else if (secondsRemaining > 0) {
          secondsRemaining--;
          if (secondsRemaining == 0) {
            qrData = '';
            shouldRefreshQr = true;
          }
        }
      });
      if (shouldRefreshQr) _refreshQrToken();
    });
  }

  void _handleProfileChange() {
    if (!mounted) return;
    setState(() {
      studentName = PreslocSession.profile.value.name;
      studentProfileImage = PreslocSession.profile.value.image;
    });
  }

  Future<void> _initStudentData() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('presloc_user_id') ?? '';
    final nama = prefs.getString('presloc_nama') ?? '';
    final nis = prefs.getString('presloc_identity') ?? '';
    final kelas = prefs.getString('presloc_kelas') ?? '';
    final profileImage = prefs.getString('presloc_profile_image') ?? '';
    PreslocSession.updateProfile(name: nama, image: profileImage);
    if (!mounted) return;
    setState(() {
      studentId = id;
      studentName = nama;
      studentNis = nis;
      studentKelas = kelas;
      studentProfileImage = profileImage;
      qrData = '';
    });

    if (id.isNotEmpty) {
      _refreshQrToken();
      _refreshStudentAttendance();
      _attendanceRefreshTimer =
          Timer.periodic(const Duration(seconds: 20), (_) {
        _refreshStudentAttendance();
      });
    }
  }

  Future<bool> _refreshQrToken() async {
    if (studentNis.isEmpty || !PreslocSession.isActive || _qrTokenRefreshing) {
      return false;
    }
    _qrTokenRefreshing = true;
    if (mounted) {
      setState(() {
        qrData = '';
        secondsRemaining = 0;
        qrTokenError = null;
      });
    }
    try {
      final result = await supabase
          .rpc(
            'presloc_issue_student_qr',
            params: PreslocSession.credentials,
          )
          .timeout(supabaseRequestTimeout);
      if (result is! Map ||
          result['token'] is! String ||
          result['expires_at'] is! String) {
        throw const FormatException('Respons token QR tidak valid.');
      }
      final expiresAt =
          DateTime.parse(result['expires_at'] as String).toLocal();
      final locationSent = await _sendLocationOnce();
      if (!mounted) return false;
      final tokenSecondsRemaining =
          expiresAt.difference(DateTime.now()).inSeconds;
      if (tokenSecondsRemaining <= 0) {
        throw StateError('Token QR kedaluwarsa sebelum dapat ditampilkan.');
      }
      setState(() {
        qrData = 'PRESLOC|${result['token']}';
        secondsRemaining = tokenSecondsRemaining;
        qrTokenError = locationSent
            ? (isInsideSchool == false
                ? 'Lokasi terkirim, tetapi Masuk hanya berlaku dalam radius sekolah. Pulang tetap bisa.'
                : null)
            : 'Lokasi belum terkirim. Masuk perlu GPS terbaru; Pulang tetap bisa.';
      });
      return true;
    } catch (error) {
      debugPrint('Gagal membuat token QR siswa: $error');
      if (!mounted) return false;
      setState(() {
        qrData = '';
        secondsRemaining = 0;
        qrTokenError = 'Gagal membuat QR. Periksa koneksi, lalu coba lagi.';
      });
      return false;
    } finally {
      _qrTokenRefreshing = false;
    }
  }

  Future<void> _refreshStudentAttendance() async {
    try {
      final result = await fetchStudentData('today');
      if (!mounted) return;
      final row = result is Map ? Map<String, dynamic>.from(result) : null;
      final active = row?['is_tracking_active'] == true;
      setState(() {
        jamMasuk = row?['jam_masuk'] as String? ?? '--:--';
        jamPulang = row?['jam_pulang'] as String? ?? '--:--';
        isTrackingActive = active;
      });
      if (active) {
        _startGpsLoop();
      } else {
        _stopGpsLoop();
      }
    } catch (error) {
      debugPrint('Gagal memperbarui status presensi siswa: $error');
    }
  }

  void _startGpsLoop() {
    if (_gpsTimer != null && _gpsTimer!.isActive) return;
    _sendLocationOnce();
    _gpsTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _sendLocationOnce();
    });

    // Foreground & Background Location Listener menggunakan AndroidSettings ForegroundNotification
    if (!kIsWeb && _positionStreamSub == null) {
      try {
        final locationSettings = AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
          intervalDuration: const Duration(seconds: 15),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Presensi Siswa Aktif (PRESLOC)',
            notificationText:
                'Pelacakan GPS latar belakang aktif memantau radius sekolah.',
            enableWakeLock: true,
            notificationIcon:
                AndroidResource(name: 'ic_launcher', defType: 'mipmap'),
          ),
        );
        _positionStreamSub = Geolocator.getPositionStream(
          locationSettings: locationSettings,
        ).listen((pos) {
          _handlePositionUpdate(pos);
        });
      } catch (_) {
        // Fallback standard location settings jika foreground notification belum didukung platform
        _positionStreamSub = Geolocator.getPositionStream(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.high),
        ).listen((pos) {
          _handlePositionUpdate(pos);
        });
      }
    }
  }

  void _stopGpsLoop() {
    _gpsTimer?.cancel();
    _gpsTimer = null;
    _positionStreamSub?.cancel();
    _positionStreamSub = null;
  }

  Future<bool> _handlePositionUpdate(Position pos) async {
    if (studentId.isEmpty) return false;
    try {
      final geofence = await GeofenceSettings.load();
      final dist = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        geofence.latitude,
        geofence.longitude,
      ).round();
      final status = dist <= geofence.radiusMeters ? 'Aman' : 'Di Luar Area';
      await supabase.rpc(
        'presloc_student_location',
        params: {
          ...PreslocSession.credentials,
          'p_latitude': pos.latitude,
          'p_longitude': pos.longitude,
          'p_distance_meters': dist,
          'p_status': status,
        },
      ).timeout(supabaseRequestTimeout);

      if (!mounted) return false;
      setState(() {
        lastDistance = dist;
        isInsideSchool = dist <= geofence.radiusMeters;
        lastUpdateLabel = 'Update ${TimeOfDay.now().format(context)} ($dist m)';
      });
      return true;
    } catch (error) {
      debugPrint('Gagal mengirim lokasi siswa: $error');
      return false;
    }
  }

  Future<bool> _sendLocationOnce() async {
    if (studentId.isEmpty) return false;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return false;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return false;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      return await _handlePositionUpdate(pos);
    } catch (error) {
      debugPrint('Gagal mengambil lokasi untuk presensi: $error');
      return false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _gpsTimer?.cancel();
    _positionStreamSub?.cancel();
    _attendanceRefreshTimer?.cancel();
    PreslocSession.profile.removeListener(_handleProfileChange);
    PreslocSession.profile.removeListener(_handleProfileChange);
    super.dispose();
  }

  String get formattedCountdown {
    final m = (secondsRemaining ~/ 60).toString().padLeft(2, '0');
    final s = (secondsRemaining % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final studentInitials = studentName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0])
        .join()
        .toUpperCase();
    final attendanceStatus = isTrackingActive
        ? 'Tracking aktif'
        : jamMasuk != '--:--'
            ? 'Presensi tercatat'
            : 'Belum presensi';
    final attendanceStatusColor =
        jamMasuk == '--:--' ? AppColors.textMuted : AppColors.green;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          children: [
            _TopHeader(
              subtitle: 'PRESENSI & BK',
              title: 'Pantauan Siswa',
              initials: studentInitials.isEmpty ? 'S' : studentInitials,
              onLogout: widget.onLogout,
            ),
            const SizedBox(height: 14),

            // Kartu Pelajar Digital
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.maroonLight, AppColors.maroon],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.maroon.withValues(alpha: 0.25),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Stack(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: const Color(0xFFF1D9DE),
                        backgroundImage: studentProfileImage.isEmpty
                            ? null
                            : MemoryImage(base64Decode(studentProfileImage)),
                        child: studentProfileImage.isEmpty
                            ? Text(
                                studentInitials.isEmpty ? 'S' : studentInitials,
                                style: const TextStyle(
                                  color: AppColors.maroon,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              )
                            : null,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: AppColors.green,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'KARTU PELAJAR DIGITAL •',
                          style: TextStyle(
                            color: Color(0xFFFFD4DA),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Halo, ${studentName.isEmpty ? 'Siswa' : studentName}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'NISN: ${studentNis.isEmpty ? '-' : studentNis}'
                          ' • ${studentKelas.isEmpty ? '-' : studentKelas}',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onLogout,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(
                      Icons.logout_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Card QR Gerbang Presensi
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(Icons.qr_code_2_rounded,
                          color: AppColors.maroon, size: 20),
                      const SizedBox(width: 6),
                      const Text(
                        'QR Gerbang Presensi',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.maroonSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.timer_outlined,
                                size: 13, color: AppColors.maroon),
                            const SizedBox(width: 4),
                            Text(
                              'Kedaluwarsa: $formattedCountdown',
                              style: const TextStyle(
                                color: AppColors.maroon,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: 200,
                    height: 200,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: qrData.isEmpty
                        ? Center(
                            child: _qrTokenRefreshing
                                ? const CircularProgressIndicator()
                                : Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      qrTokenError ??
                                          'QR belum tersedia. Ketuk Perbarui Kode QR untuk mencoba lagi.',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ),
                          )
                        : QrImageView(
                            data: qrData,
                            version: QrVersions.auto,
                            backgroundColor: Colors.white,
                            eyeStyle: const QrEyeStyle(
                              eyeShape: QrEyeShape.square,
                              color: AppColors.maroon,
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    qrTokenError ??
                        (_qrTokenRefreshing
                            ? 'Membuat QR aman...'
                            : 'Tunjukkan ke Guru BK saat Masuk atau Pulang'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: qrTokenError == null
                          ? AppColors.textMuted
                          : AppColors.red,
                      fontSize: 11.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: studentNis.isEmpty || _qrTokenRefreshing
                        ? null
                        : () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final refreshed = await _refreshQrToken();
                            if (!mounted || !refreshed) return;
                            messenger.showSnackBar(
                              const SnackBar(
                                  content: Text('Kode QR telah diperbarui')),
                            );
                          },
                    icon: const Icon(Icons.refresh_rounded,
                        size: 17, color: AppColors.maroon),
                    label: const Text(
                      'Perbarui Kode QR',
                      style: TextStyle(
                        color: AppColors.maroon,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Status Kehadiran
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.maroonSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.calendar_today_rounded,
                            color: AppColors.maroon, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Status Kehadiran',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              'Hari Ini • $attendanceStatus',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: jamMasuk == '--:--'
                              ? AppColors.bg
                              : AppColors.greenSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle_outline,
                                size: 14, color: attendanceStatusColor),
                            const SizedBox(width: 4),
                            Text(
                              attendanceStatus,
                              style: TextStyle(
                                color: attendanceStatusColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _TimeBox(
                          label: 'Jam Masuk',
                          time: jamMasuk,
                          sub: jamMasuk == '--:--' ? 'Belum Masuk' : 'Tercatat',
                          subColor: jamMasuk == '--:--'
                              ? AppColors.textMuted
                              : AppColors.green,
                          icon: Icons.login_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _TimeBox(
                          label: 'Jam Pulang',
                          time: jamPulang,
                          sub: jamPulang == '--:--'
                              ? 'Belum Pulang'
                              : 'Sudah Pulang',
                          subColor: jamPulang == '--:--'
                              ? AppColors.maroon
                              : AppColors.green,
                          icon: Icons.logout_rounded,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Status Lokasi Siswa
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.maroonSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.radar_rounded,
                            color: AppColors.maroon, size: 18),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Status Lokasi Siswa',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              'Radius Sekolah SMA Negeri 1',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isTrackingActive
                              ? AppColors.greenSoft
                              : AppColors.bg,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          isTrackingActive ? '• AKTIF' : 'NONAKTIF',
                          style: TextStyle(
                            color: isTrackingActive
                                ? AppColors.green
                                : AppColors.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.maroon.withValues(alpha: 0.08),
                          AppColors.maroon.withValues(alpha: 0.82),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.my_location,
                                  size: 13, color: AppColors.green),
                              const SizedBox(width: 5),
                              Text(
                                isInsideSchool == null
                                    ? 'Menunggu lokasi GPS'
                                    : isInsideSchool!
                                        ? 'Dalam Radius Presensi'
                                        : 'Di Luar Radius Presensi',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 36),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              lastDistance == null
                                  ? 'Jarak lokasi belum tersedia'
                                  : 'Jarak dari sekolah: $lastDistance meter',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              TimeOfDay.now().format(context),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        lastUpdateLabel,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                      const Icon(
                        Icons.location_searching_rounded,
                        color: AppColors.maroon,
                        size: 17,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeBox extends StatelessWidget {
  const _TimeBox({
    required this.label,
    required this.time,
    required this.sub,
    required this.subColor,
    required this.icon,
  });

  final String label;
  final String time;
  final String sub;
  final Color subColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: subColor),
              const SizedBox(width: 5),
              Text(
                label,
                style:
                    const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                time,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 4),
              const Text(
                'WIB',
                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            style: TextStyle(
              color: subColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. GURU BK SHELL & DASHBOARD
// ============================================================================
class GuruShell extends StatefulWidget {
  const GuruShell({super.key});

  @override
  State<GuruShell> createState() => _GuruShellState();
}

class _GuruShellState extends State<GuruShell> {
  int index = 0;

  Future<void> logout() async {
    PreslocSession.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('presloc_role');
    await prefs.remove('presloc_identity');
    await prefs.remove('presloc_user_id');
    await prefs.remove('presloc_nama');
    await prefs.remove('presloc_kelas');
    await prefs.remove('presloc_profile_image');
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      GuruDashboard(
        onNavigate: (page) => setState(() => index = page),
        onLogout: logout,
        onOpenReports: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SemesterReportPage()),
          );
        },
      ),
      const ScanPage(),
      const MapPage(),
      const AttendancePage(),
      const WarningPage(),
      const ManageStudentsPage(),
      ProfilePage(onLogout: logout, role: 'Guru BK'),
    ];
    return Scaffold(
      body: pages[index],
      bottomNavigationBar: _BottomBar(
        index: index,
        showOnlySelectedLabel: true,
        labels: const [
          'Pantauan',
          'Scan',
          'Peta Area',
          'Presensi',
          'Peringatan',
          'Siswa',
          'Profil',
        ],
        icons: const [
          Icons.analytics_outlined,
          Icons.qr_code_scanner_rounded,
          Icons.location_on_outlined,
          Icons.assignment_outlined,
          Icons.notifications_active_outlined,
          Icons.people_alt_outlined,
          Icons.person_outline_rounded,
        ],
        onTap: (value) => setState(() => index = value),
      ),
    );
  }
}

class GuruDashboard extends StatefulWidget {
  const GuruDashboard({
    super.key,
    required this.onNavigate,
    required this.onLogout,
    required this.onOpenReports,
  });

  final ValueChanged<int> onNavigate;
  final VoidCallback onLogout;
  final VoidCallback onOpenReports;

  @override
  State<GuruDashboard> createState() => _GuruDashboardState();
}

class _GuruDashboardState extends State<GuruDashboard> {
  int hadirCount = 0;
  int diLuarAreaCount = 0;
  int belumAktifCount = 0;
  int totalStudents = 0;
  bool hasLocationData = false;
  String guruName = 'Guru BK';
  String lastUpdateTime = '--:--';
  String? statsError;
  bool statsLoading = true;
  Timer? _statsRefreshTimer;
  StreamSubscription? _settingsSub;
  String guruProfileImage = '';

  @override
  void initState() {
    super.initState();
    _loadGuruName();
    PreslocSession.profile.addListener(_handleProfileChange);
    _loadStats();
    _statsRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _loadStats();
    });
  }

  Future<void> _loadGuruName() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final savedName = prefs.getString('presloc_nama')?.trim() ?? '';
    final savedImage = prefs.getString('presloc_profile_image') ?? '';
    PreslocSession.updateProfile(
      name: savedName.isEmpty ? 'Guru BK' : savedName,
      image: savedImage,
    );
    setState(() {
      guruName = savedName.isEmpty ? 'Guru BK' : savedName;
      guruProfileImage = savedImage;
    });
  }

  void _handleProfileChange() {
    if (!mounted) return;
    setState(() {
      guruName = PreslocSession.profile.value.name.isEmpty
          ? 'Guru BK'
          : PreslocSession.profile.value.name;
      guruProfileImage = PreslocSession.profile.value.image;
    });
  }

  Future<void> _loadStats() async {
    try {
      final data = Map<String, dynamic>.from(
        await fetchGuruData('dashboard', startDate: DateTime.now()) as Map,
      );
      final students =
          List<Map<String, dynamic>>.from(data['students'] as List);
      final attendance =
          List<Map<String, dynamic>>.from(data['attendance'] as List);
      final locations =
          List<Map<String, dynamic>>.from(data['locations'] as List);
      final trackingStudentIds = attendance
          .where(isTrackingAttendanceToday)
          .map((row) => row['student_id'] as String)
          .toSet();
      final activeLocations = locations
          .where(
              (location) => trackingStudentIds.contains(location['student_id']))
          .toList();
      final totalStudents = students.length;
      final hadir = attendance
          .where((row) => (row['jam_masuk'] as String?)?.isNotEmpty == true)
          .length;
      final geofence = await GeofenceSettings.load();
      final outside = activeLocations.where((l) {
        final latitude = (l['latitude'] as num?)?.toDouble();
        final longitude = (l['longitude'] as num?)?.toDouble();
        if (latitude == null || longitude == null) return false;
        final distance = Geolocator.distanceBetween(
          latitude,
          longitude,
          geofence.latitude,
          geofence.longitude,
        );
        return distance > geofence.radiusMeters;
      }).length;

      if (!mounted) return;
      setState(() {
        hadirCount = hadir;
        diLuarAreaCount = outside;
        hasLocationData = activeLocations.isNotEmpty;
        belumAktifCount =
            (totalStudents - hadir) > 0 ? (totalStudents - hadir) : 0;
        this.totalStudents = totalStudents;
        lastUpdateTime = TimeOfDay.now().format(context);
        statsError = null;
        statsLoading = false;
      });

      _settingsSub ??= supabase
          .from('school_settings')
          .stream(primaryKey: ['id'])
          .eq('id', 1)
          .listen(
            (_) => _loadStats(),
            onError: (Object error, StackTrace stackTrace) {
              debugPrint('Realtime school_settings dashboard gagal: $error');
            },
          );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        statsError = 'Gagal memuat ringkasan: $error';
        statsLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _statsRefreshTimer?.cancel();
    _settingsSub?.cancel();
    PreslocSession.profile.removeListener(_handleProfileChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TopHeader(
              subtitle: 'PRESENSI & BK',
              title: 'Pantauan BK',
              initials: guruName
                  .split(RegExp(r'\s+'))
                  .where((part) => part.isNotEmpty)
                  .take(2)
                  .map((part) => part[0])
                  .join()
                  .toUpperCase(),
              onLogout: widget.onLogout,
            ),
            const SizedBox(height: 14),

            // Banner Selamat Pagi
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.maroonLight, AppColors.maroon],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          image: guruProfileImage.isEmpty
                              ? null
                              : DecorationImage(
                                  image: MemoryImage(
                                    base64Decode(guruProfileImage),
                                  ),
                                  fit: BoxFit.cover,
                                ),
                        ),
                        child: guruProfileImage.isEmpty
                            ? const Icon(
                                Icons.shield_rounded,
                                color: Colors.white,
                                size: 26,
                              )
                            : null,
                      ),
                      Positioned(
                        right: -1,
                        bottom: -1,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: AppColors.green,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SELAMAT DATANG',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        Text(
                          guruName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Text(
                          'Guru Bimbingan Konseling',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      '• Aktif',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Ringkasan Kehadiran Hari Ini',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                Text(
                  'Update: $lastUpdateTime',
                  style: const TextStyle(color: AppColors.maroon, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _SummaryCard(
                    value: '$hadirCount',
                    title: 'Hadir di Kelas',
                    badge: 'Total $totalStudents',
                    badgeBg: AppColors.greenSoft,
                    badgeColor: AppColors.green,
                    icon: Icons.check_circle_outline,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SummaryCard(
                    value: '$diLuarAreaCount',
                    title: 'Di Luar Area',
                    badge: diLuarAreaCount > 0
                        ? 'Kritis'
                        : hasLocationData
                            ? 'Aman'
                            : 'Belum ada',
                    badgeBg: diLuarAreaCount > 0
                        ? AppColors.redSoft
                        : hasLocationData
                            ? AppColors.greenSoft
                            : AppColors.bg,
                    badgeColor: diLuarAreaCount > 0
                        ? AppColors.red
                        : hasLocationData
                            ? AppColors.green
                            : AppColors.textMuted,
                    icon: Icons.warning_amber_rounded,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SummaryCard(
                    value: '$belumAktifCount',
                    title: 'Belum Aktif',
                    badge: 'Belum absen',
                    badgeBg: AppColors.amberSoft,
                    badgeColor: AppColors.amber,
                    icon: Icons.assignment_late_outlined,
                  ),
                ),
              ],
            ),
            if (statsError != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.redSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  statsError!,
                  style: const TextStyle(
                    color: AppColors.red,
                    fontSize: 12,
                  ),
                ),
              ),
            ] else if (statsLoading) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 16),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Menu Pemantauan BK',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                TextButton.icon(
                  onPressed: widget.onOpenReports,
                  icon: const Icon(Icons.summarize_outlined, size: 17),
                  label: const Text('Rekap semester'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.maroon,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 700;
                return GridView.count(
                  crossAxisCount: isWide ? 3 : 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: isWide ? 164 : 154,
                  children: [
                    _MenuCard(
                      icon: Icons.qr_code_scanner_rounded,
                      title: 'Scan QR Siswa',
                      subtitle: 'Pindai presensi cepat masuk & pulang',
                      page: 1,
                      onTap: widget.onNavigate,
                    ),
                    _MenuCard(
                      icon: Icons.radar_rounded,
                      title: 'Peta Radius',
                      subtitle: 'Pantau dan atur geofence sekolah',
                      page: 2,
                      onTap: widget.onNavigate,
                    ),
                    _MenuCard(
                      icon: Icons.assignment_rounded,
                      title: 'Daftar Presensi',
                      subtitle: 'Data kehadiran per kelas & status',
                      page: 3,
                      onTap: widget.onNavigate,
                    ),
                    _MenuCard(
                      icon: Icons.notifications_active_outlined,
                      title: 'Log Peringatan',
                      subtitle: 'Catatan siswa melintas luar zona',
                      page: 4,
                      onTap: widget.onNavigate,
                    ),
                    _MenuCard(
                      icon: Icons.people_alt_rounded,
                      title: 'Kelola Siswa',
                      subtitle: 'CRUD & Import Excel (.xlsx)',
                      page: 5,
                      onTap: widget.onNavigate,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),

            // Banner Peringatan Terkini
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: diLuarAreaCount > 0
                    ? AppColors.redSoft
                    : hasLocationData
                        ? AppColors.greenSoft
                        : AppColors.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (diLuarAreaCount > 0
                          ? AppColors.red
                          : hasLocationData
                              ? AppColors.green
                              : AppColors.textMuted)
                      .withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: diLuarAreaCount > 0
                        ? AppColors.red
                        : hasLocationData
                            ? AppColors.green
                            : AppColors.textMuted,
                    radius: 18,
                    child: Icon(
                      diLuarAreaCount > 0
                          ? Icons.warning_rounded
                          : hasLocationData
                              ? Icons.check_circle_rounded
                              : Icons.hourglass_empty_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          diLuarAreaCount > 0
                              ? 'PERINGATAN TERKINI'
                              : hasLocationData
                                  ? 'STATUS PERIMETER AMAN'
                                  : 'MENUNGGU DATA LOKASI',
                          style: TextStyle(
                            color: diLuarAreaCount > 0
                                ? AppColors.red
                                : hasLocationData
                                    ? AppColors.green
                                    : AppColors.textMuted,
                            fontWeight: FontWeight.w800,
                            fontSize: 10.5,
                          ),
                        ),
                        Text(
                          diLuarAreaCount > 0
                              ? '$diLuarAreaCount siswa terdeteksi di luar radius sekolah'
                              : hasLocationData
                                  ? 'Data lokasi siswa berada dalam radius aman'
                                  : 'Belum ada data lokasi siswa terbaru',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: () => widget.onNavigate(4),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.maroon,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      minimumSize: Size.zero,
                    ),
                    child:
                        const Text('Tinjau ->', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.value,
    required this.title,
    required this.badge,
    required this.badgeBg,
    required this.badgeColor,
    required this.icon,
  });

  final String value;
  final String title;
  final String badge;
  final Color badgeBg;
  final Color badgeColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: badgeColor, size: 18),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: badgeColor,
            ),
          ),
          Text(
            title,
            style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.page,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final int page;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onTap(page),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: AppColors.maroon,
                  child: Icon(icon, color: Colors.white, size: 19),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: AppColors.textMuted),
              ],
            ),
            const Spacer(),
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(color: AppColors.textMuted, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 4. SCAN QR SISWA (GURU BK)
// ============================================================================
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  String mode = 'Masuk';
  String scannedIdentity = '';
  String scannedStudentName = 'Belum ada siswa dipindai';
  String scannedStudentInfo = '';
  String? scannedStudentId;
  String? scannedQrToken;
  bool saving = false;
  MobileScannerController? scannerController;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
      );
    }
  }

  @override
  void dispose() {
    scannerController?.dispose();
    super.dispose();
  }

  Future<void> _onQrDetected(String rawValue) async {
    final qrToken = extractQrToken(rawValue);
    if (qrToken == null) return;
    setState(() {
      scannedIdentity = rawValue;
      scannedStudentId = null;
      scannedQrToken = null;
      scannedStudentName = 'Memeriksa QR siswa...';
      scannedStudentInfo = '';
    });

    try {
      final result = await supabase.rpc(
        'presloc_scan_qr',
        params: {
          ...PreslocSession.credentials,
          'p_qr_token': qrToken,
        },
      ).timeout(supabaseRequestTimeout);
      if (!mounted) return;
      if (result is Map) {
        final user = Map<String, dynamic>.from(result);
        setState(() {
          scannedStudentId = user['id'] as String?;
          scannedQrToken = qrToken;
          scannedStudentName = user['nama'] as String? ?? 'Siswa';
          scannedStudentInfo =
              'Kelas: ${user['kelas'] ?? '-'} • NIS: ${user['nis_or_email'] ?? '-'}';
        });
      } else {
        setState(() {
          scannedStudentName = 'QR tidak berlaku';
          scannedStudentInfo = 'Kode QR kedaluwarsa atau sudah digunakan.';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        scannedIdentity = '';
        scannedStudentName = 'Gagal memeriksa QR';
        scannedStudentInfo = '$error';
      });
    }
  }

  Future<void> confirmAttendance() async {
    if (scannedIdentity.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pindai QR siswa terlebih dahulu')),
      );
      return;
    }
    if (scannedStudentId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('QR belum terhubung ke akun siswa.')),
      );
      return;
    }
    if (scannedQrToken == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pindai QR baru yang masih berlaku terlebih dahulu.'),
        ),
      );
      return;
    }
    setState(() => saving = true);
    final attendanceTime = TimeOfDay.now().format(context);

    try {
      await runGuruAction(
        'attendance',
        studentId: scannedStudentId,
        mode: mode,
        attendanceTime: attendanceTime,
        attendanceDate: todayIsoDate(),
        qrToken: scannedQrToken,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        saving = false;
        scannedQrToken = null;
        scannedIdentity = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Presensi gagal disimpan: $error')),
      );
      return;
    }

    if (!mounted) return;
    setState(() {
      saving = false;
      scannedQrToken = null;
      scannedIdentity = '';
    });
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.check_circle_outline_rounded,
          color: AppColors.green,
          size: 44,
        ),
        title: Text('Presensi $mode Berhasil'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              scannedStudentName,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(scannedStudentInfo),
            const SizedBox(height: 8),
            Text('Waktu: $attendanceTime'),
            const SizedBox(height: 8),
            Text(
              mode == 'Masuk'
                  ? 'Pelacakan lokasi siswa telah diaktifkan.'
                  : 'Pelacakan lokasi siswa telah dihentikan.',
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(backgroundColor: AppColors.maroon),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() {
      scannedStudentId = null;
      scannedStudentName = 'Belum ada siswa dipindai';
      scannedStudentInfo = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final scannedInitials = scannedStudentName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0])
        .join()
        .toUpperCase();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _TopHeader(
              subtitle: 'PRESENSI & BK',
              title: 'Scan QR Siswa',
              initials: 'BK',
            ),
            const SizedBox(height: 14),

            // Toggle Masuk / Pulang
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: ['Masuk', 'Pulang'].map((value) {
                  final active = mode == value;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => mode = value),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        decoration: BoxDecoration(
                          color: active ? AppColors.maroon : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              value == 'Masuk'
                                  ? Icons.login_rounded
                                  : Icons.logout_rounded,
                              size: 16,
                              color:
                                  active ? Colors.white : AppColors.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              value,
                              style: TextStyle(
                                color:
                                    active ? Colors.white : AppColors.textMuted,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 14),

            // Area Kamera Scanner
            Container(
              height: 280,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFF23272D),
                borderRadius: BorderRadius.circular(20),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  if (scannerController == null)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.qr_code_scanner_rounded,
                                color: Colors.white54, size: 54),
                            SizedBox(height: 10),
                            Text(
                              'Pemindai QR memerlukan kamera Android/iOS.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    MobileScanner(
                      controller: scannerController!,
                      onDetect: (capture) {
                        final barcode = capture.barcodes.isEmpty
                            ? null
                            : capture.barcodes.first;
                        final value = barcode?.rawValue;
                        if (value != null &&
                            extractQrToken(value) != null &&
                            scannedIdentity != value) {
                          _onQrDetected(value);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('QR siswa berhasil dipindai'),
                            ),
                          );
                        }
                      },
                    ),
                  Positioned(
                    top: 14,
                    left: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.circle,
                            color: scannerController == null
                                ? AppColors.textMuted
                                : AppColors.green,
                            size: 9,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            scannerController == null
                                ? 'KAMERA TIDAK TERSEDIA'
                                : 'KAMERA AKTIF',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Card Siswa Terdeteksi
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: AppColors.maroonSoft,
                        child: Text(
                          scannedInitials.isEmpty ? 'QR' : scannedInitials,
                          style: const TextStyle(
                            color: AppColors.maroon,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              scannedStudentName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              scannedStudentInfo,
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: scannedIdentity.isNotEmpty
                              ? AppColors.greenSoft
                              : AppColors.bg,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          scannedIdentity.isNotEmpty
                              ? 'Terdeteksi'
                              : 'Menunggu',
                          style: TextStyle(
                            color: scannedIdentity.isNotEmpty
                                ? AppColors.green
                                : AppColors.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.verified_user_outlined,
                            color: AppColors.green),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Validasi lokasi saat presensi masuk',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                'Server memeriksa lokasi terbaru & radius sekolah',
                                style: TextStyle(
                                  color: AppColors.green,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.verified_outlined, color: AppColors.green),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: confirmAttendance,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.maroon,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.how_to_reg_rounded, size: 19),
                      label: const Text(
                        'KONFIRMASI PRESENSI',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.maroonSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline,
                      color: AppColors.maroon, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      mode == 'Masuk'
                          ? 'Mode Masuk: Mencatat waktu kedatangan & mengaktifkan geofence radius sekolah siswa.'
                          : 'Mode Pulang: Mencatat kepulangan & menonaktifkan pelacakan GPS siswa.',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 5. DAFTAR KEHADIRAN
// ============================================================================
class AttendancePage extends StatefulWidget {
  const AttendancePage({super.key});

  @override
  State<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends State<AttendancePage> {
  final TextEditingController searchController = TextEditingController();
  String query = '';
  String selectedFilter = 'Semua';
  List<Map<String, dynamic>> studentList = [];
  bool loading = true;
  String? errorMessage;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _fetchAttendance();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _fetchAttendance();
    });
  }

  Future<void> _fetchAttendance() async {
    try {
      final data = Map<String, dynamic>.from(
        await fetchGuruData(
          'attendance_today',
          startDate: DateTime.now(),
        ) as Map,
      );
      final usersRes =
          List<Map<String, dynamic>>.from(data['students'] as List);
      final attRes =
          List<Map<String, dynamic>>.from(data['attendance'] as List);
      final locRes = List<Map<String, dynamic>>.from(data['locations'] as List);

      final attMap = <String, Map<String, dynamic>>{};
      for (final a in attRes) {
        attMap[a['student_id'] as String] = a;
      }

      final locMap = <String, Map<String, dynamic>>{};
      for (final l in locRes) {
        locMap[l['student_id'] as String] = l;
      }

      final List<Map<String, dynamic>> combined = [];
      for (final u in usersRes) {
        final id = u['id'] as String;
        final nama = u['nama'] as String? ?? 'Siswa';
        final att = attMap[id];
        final loc = locMap[id];

        final jamMasuk = att?['jam_masuk'] as String? ?? '--:--';
        final hasAttended = att != null && jamMasuk != '--:--';

        String status = 'Belum Absen';
        bool? isOk;

        if (hasAttended) {
          if (loc != null) {
            final locStatus = loc['status'] as String? ?? 'Aman';
            if (locStatus == 'Di Luar Area') {
              status = 'Di Luar Area';
              isOk = false;
            } else if (locStatus == 'Tidak Terpantau') {
              status = 'Tidak Terpantau';
              isOk = false;
            } else {
              status = 'Hadir';
              isOk = true;
            }
          } else {
            status = 'Hadir';
            isOk = true;
          }
        } else {
          status = 'Belum Absen';
          isOk = null;
        }

        final initials = nama
            .trim()
            .split(' ')
            .map((p) => p.isNotEmpty ? p[0] : '')
            .take(2)
            .join();

        combined.add({
          'initials': initials.isEmpty ? 'S' : initials,
          'nama': nama,
          'jam': jamMasuk,
          'status': status,
          'isOk': isOk,
          'kelas': u['kelas'] ?? '',
        });
      }

      if (!mounted) return;
      setState(() {
        studentList = combined;
        loading = false;
        errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        errorMessage = 'Gagal memuat data presensi: $error';
      });
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayItems = studentList.map((s) {
      return (
        s['initials'] as String,
        s['nama'] as String,
        s['jam'] as String,
        s['status'] as String,
        s['isOk'] as bool?,
      );
    }).toList();

    final filtered = displayItems.where((item) {
      final matchesQuery =
          '${item.$1} ${item.$2} ${item.$4}'.toLowerCase().contains(
                query.toLowerCase(),
              );
      final matchesFilter = selectedFilter == 'Semua' ||
          (selectedFilter == 'Hadir' && item.$5 == true) ||
          (selectedFilter == 'Kritis' && item.$5 == false);
      return matchesQuery && matchesFilter;
    }).toList();

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.maroonLight, AppColors.maroon],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  Icon(Icons.assignment_rounded, color: Colors.white),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Daftar Kehadiran',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          'Presensi Harian & Geofence Siswa',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: searchController,
              onChanged: (value) => setState(() => query = value),
              decoration: InputDecoration(
                hintText: 'Cari nama siswa atau status...',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: ['Semua', 'Hadir', 'Kritis'].map((f) {
                final active = selectedFilter == f;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f),
                    selected: active,
                    selectedColor: AppColors.maroon,
                    labelStyle: TextStyle(
                      color: active ? Colors.white : AppColors.textDark,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                    onSelected: (_) => setState(() => selectedFilter = f),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            errorMessage!,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : filtered.isEmpty
                        ? const Center(
                            child: Text('Belum ada data sesuai pencarian.'),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, index) {
                              final item = filtered[index];
                              final isAlert = item.$5 == false;
                              final isOk = item.$5 == true;
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isAlert
                                        ? AppColors.red.withValues(alpha: 0.4)
                                        : AppColors.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: isAlert
                                          ? AppColors.redSoft
                                          : isOk
                                              ? AppColors.greenSoft
                                              : AppColors.bg,
                                      child: Text(
                                        item.$1,
                                        style: TextStyle(
                                          color: isAlert
                                              ? AppColors.red
                                              : isOk
                                                  ? AppColors.green
                                                  : AppColors.textMuted,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.$2,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Masuk: ${item.$3} WIB',
                                            style: const TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: isAlert
                                            ? AppColors.redSoft
                                            : isOk
                                                ? AppColors.greenSoft
                                                : AppColors.bg,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        item.$4,
                                        style: TextStyle(
                                          color: isAlert
                                              ? AppColors.red
                                              : isOk
                                                  ? AppColors.green
                                                  : AppColors.textMuted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class AttendanceSemester {
  const AttendanceSemester({
    required this.academicYearStart,
    required this.term,
  });

  final int academicYearStart;
  final int term;

  String get label => term == 1
      ? 'Ganjil $academicYearStart/${academicYearStart + 1}'
      : 'Genap $academicYearStart/${academicYearStart + 1}';

  DateTime get start => term == 1
      ? DateTime(academicYearStart, 7)
      : DateTime(academicYearStart + 1);

  DateTime get end => term == 1
      ? DateTime(academicYearStart, 12, 31)
      : DateTime(academicYearStart + 1, 6, 30);

  String get id => '$academicYearStart-$term';
}

class SemesterReportPage extends StatefulWidget {
  const SemesterReportPage({super.key});

  @override
  State<SemesterReportPage> createState() => _SemesterReportPageState();
}

class _SemesterReportPageState extends State<SemesterReportPage> {
  late final List<AttendanceSemester> semesters = _buildSemesters();
  late AttendanceSemester selectedSemester = semesters.first;
  String selectedClass = 'Semua kelas';
  List<String> classes = [];
  List<Map<String, dynamic>> students = [];
  List<Map<String, dynamic>> attendanceRows = [];
  bool loading = true;
  String? errorMessage;

  List<AttendanceSemester> _buildSemesters() {
    final now = DateTime.now();
    final currentYearStart = now.month >= 7 ? now.year : now.year - 1;
    final currentTerm = now.month >= 7 ? 1 : 2;
    final result = <AttendanceSemester>[];
    for (var year = currentYearStart; year >= currentYearStart - 5; year--) {
      result.add(AttendanceSemester(academicYearStart: year, term: 1));
      if (year != currentYearStart || currentTerm == 2) {
        result.add(AttendanceSemester(academicYearStart: year, term: 2));
      }
    }
    return result;
  }

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  Future<void> _loadReport() async {
    setState(() {
      loading = true;
      errorMessage = null;
    });
    try {
      final result = Map<String, dynamic>.from(
        await fetchGuruData(
          'report',
          startDate: selectedSemester.start,
          endDate: selectedSemester.end,
        ) as Map,
      );
      final userRows =
          List<Map<String, dynamic>>.from(result['students'] as List);
      final classNames = userRows
          .map((student) => student['kelas'] as String? ?? '')
          .where((name) => name.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      final attendanceResult =
          List<Map<String, dynamic>>.from(result['attendance'] as List);

      if (!mounted) return;
      setState(() {
        classes = classNames;
        if (selectedClass != 'Semua kelas' &&
            !classNames.contains(selectedClass)) {
          selectedClass = 'Semua kelas';
        }
        students = userRows;
        attendanceRows = attendanceResult;
        loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        errorMessage = 'Rekap tidak dapat dimuat: $error';
      });
    }
  }

  String todayDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  List<Map<String, dynamic>> get filteredStudents {
    final countByStudent = <String, int>{};
    for (final row in attendanceRows) {
      final studentId = row['student_id'] as String?;
      final checkIn = row['jam_masuk'] as String?;
      if (studentId != null && checkIn != null && checkIn.isNotEmpty) {
        countByStudent.update(studentId, (count) => count + 1,
            ifAbsent: () => 1);
      }
    }
    return students.where((student) {
      return selectedClass == 'Semua kelas' ||
          student['kelas'] == selectedClass;
    }).map((student) {
      return {
        ...student,
        'jumlah_presensi': countByStudent[student['id']] ?? 0,
      };
    }).toList();
  }

  int get totalCheckIns => filteredStudents.fold<int>(
        0,
        (total, student) => total + (student['jumlah_presensi'] as int),
      );

  Future<void> _exportReport() async {
    final excel = xl.Excel.createExcel();
    final sheet = excel['Rekap Semester'];
    sheet.appendRow([
      xl.TextCellValue('Rekap Presensi Semester'),
      xl.TextCellValue(selectedSemester.label),
    ]);
    sheet.appendRow([
      xl.TextCellValue('Kelas'),
      xl.TextCellValue(selectedClass),
    ]);
    sheet.appendRow([
      xl.TextCellValue('Nama siswa'),
      xl.TextCellValue('NIS / Email'),
      xl.TextCellValue('Kelas'),
      xl.TextCellValue('Hari tercatat hadir'),
    ]);
    for (final student in filteredStudents) {
      sheet.appendRow([
        xl.TextCellValue(student['nama'] as String? ?? '-'),
        xl.TextCellValue(student['nis_or_email'] as String? ?? '-'),
        xl.TextCellValue(student['kelas'] as String? ?? '-'),
        xl.IntCellValue(student['jumlah_presensi'] as int),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) {
      throw StateError('Berkas Excel gagal dibuat.');
    }
    try {
      final result = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan rekap presensi',
        fileName: 'rekap-presensi-${selectedSemester.id}.xlsx',
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
        bytes: Uint8List.fromList(bytes),
      );
      if (result != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rekap Excel berhasil disimpan')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan rekap: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reportStudents = filteredStudents;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rekap Absensi Semester'),
        foregroundColor: Colors.white,
        backgroundColor: AppColors.maroon,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<AttendanceSemester>(
                      initialValue: selectedSemester,
                      decoration: const InputDecoration(
                        labelText: 'Semester',
                        border: OutlineInputBorder(),
                      ),
                      items: semesters
                          .map((semester) => DropdownMenuItem(
                                value: semester,
                                child: Text(semester.label),
                              ))
                          .toList(),
                      onChanged: (semester) {
                        if (semester == null) return;
                        setState(() => selectedSemester = semester);
                        _loadReport();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: selectedClass,
                      decoration: const InputDecoration(
                        labelText: 'Kelas',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        'Semua kelas',
                        ...classes,
                      ]
                          .map((name) => DropdownMenuItem(
                                value: name,
                                child:
                                    Text(name, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (name) {
                        if (name != null) setState(() => selectedClass = name);
                      },
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: _SummaryCard(
                      value: '${reportStudents.length}',
                      title: 'Siswa',
                      badge: selectedSemester.term == 1 ? 'Ganjil' : 'Genap',
                      badgeBg: AppColors.maroonSoft,
                      badgeColor: AppColors.maroon,
                      icon: Icons.groups_2_outlined,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SummaryCard(
                      value: '$totalCheckIns',
                      title: 'Presensi tercatat',
                      badge: 'Semester',
                      badgeBg: AppColors.greenSoft,
                      badgeColor: AppColors.green,
                      icon: Icons.event_available_outlined,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: loading ? null : _exportReport,
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Unduh laporan Excel'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.maroon,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (errorMessage != null)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(errorMessage!, textAlign: TextAlign.center),
                  ),
                ),
              )
            else if (reportStudents.isEmpty)
              const Expanded(
                child: Center(
                    child: Text('Belum ada data siswa untuk kelas ini.')),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  itemCount: reportStudents.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final student = reportStudents[index];
                    final count = student['jumlah_presensi'] as int;
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: AppColors.maroonSoft,
                            child: Icon(Icons.person, color: AppColors.maroon),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  student['nama'] as String? ?? 'Siswa',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '${student['kelas'] ?? '-'} • ${student['nis_or_email'] ?? '-'}',
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '$count hari',
                            style: const TextStyle(
                              color: AppColors.maroon,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 6. PETA PEMANTAUAN
// ============================================================================
class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final MapController _mapController = MapController();
  GeofenceSettings geofence = const GeofenceSettings();
  Position? position;
  bool loadingLocation = false;
  String locationStatus = 'Belum ada data lokasi siswa';
  String? locationsError;
  List<Map<String, dynamic>> trackedStudents = [];
  int selectedIndex = 0;
  Timer? _locationsRefreshTimer;
  StreamSubscription? _settingsSub;

  @override
  void initState() {
    super.initState();
    _loadGeofenceSettings();
    _fetchLocations();
    _locationsRefreshTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _fetchLocations());
    _subscribeToGeofenceSettings();
  }

  void _subscribeToGeofenceSettings() {
    try {
      _settingsSub = supabase
          .from('school_settings')
          .stream(primaryKey: ['id'])
          .eq('id', 1)
          .listen(
            (rows) async {
              if (rows.isEmpty) return;
              final settings = GeofenceSettings.fromRow(rows.first);
              await settings.cacheLocally();
              if (!mounted) return;
              setState(() {
                geofence = settings;
                locationStatus = 'Pengaturan sekolah diperbarui';
              });
              _mapController.move(
                ll.LatLng(settings.latitude, settings.longitude),
                15.5,
              );
              await _fetchLocations();
            },
            onError: (Object error, StackTrace stackTrace) {
              debugPrint('Realtime school_settings gagal: $error');
            },
          );
    } catch (error) {
      debugPrint('Tidak dapat berlangganan school_settings: $error');
    }
  }

  Future<void> _loadGeofenceSettings() async {
    final settings = await GeofenceSettings.load();
    if (!mounted) return;
    setState(() => geofence = settings);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _mapController.move(
        ll.LatLng(settings.latitude, settings.longitude),
        15.2,
      );
    });
  }

  Future<void> _fetchLocations() async {
    try {
      final settings = await GeofenceSettings.load();
      final results = await Future.wait([
        fetchGuruData('locations'),
        fetchGuruData(
          'attendance_today',
          startDate: DateTime.now(),
        ),
      ]);
      final locs = results[0] as List;
      final attendanceData = Map<String, dynamic>.from(results[1] as Map);
      final attendance = List<Map<String, dynamic>>.from(
        attendanceData['attendance'] as List,
      );
      final trackingStudentIds = attendance
          .where(isTrackingAttendanceToday)
          .map((row) => row['student_id'] as String)
          .toSet();

      final List<Map<String, dynamic>> list = [];
      for (final rawLocation in locs) {
        final l = Map<String, dynamic>.from(rawLocation as Map);
        final sid = l['student_id'] as String;
        if (!trackingStudentIds.contains(sid)) continue;
        final nama = l['nama'] as String? ?? 'Siswa';
        final nis = l['nis_or_email'] as String? ?? '';
        final kelas = l['kelas'] as String? ?? '';
        final latitude = (l['latitude'] as num).toDouble();
        final longitude = (l['longitude'] as num).toDouble();
        final dist = Geolocator.distanceBetween(
          latitude,
          longitude,
          settings.latitude,
          settings.longitude,
        ).round();
        final status = dist <= settings.radiusMeters ? 'Aman' : 'Di Luar Area';
        final initials = nama
            .trim()
            .split(' ')
            .map((p) => p.isNotEmpty ? p[0] : '')
            .take(2)
            .join();

        list.add({
          'student_id': sid,
          'nama': nama,
          'nis': nis,
          'kelas': kelas,
          'initials': initials.isEmpty ? 'S' : initials,
          'latitude': latitude,
          'longitude': longitude,
          'jarak_meter': dist,
          'status': status,
          'updated_at': l['updated_at'] ?? '',
        });
      }

      if (!mounted) return;
      setState(() {
        geofence = settings;
        trackedStudents = list;
        locationsError = null;
        if (list.isNotEmpty) {
          locationStatus =
              'GPS riil sinkron (${TimeOfDay.now().format(context)})';
        } else {
          locationStatus = 'Belum ada data lokasi siswa';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        locationsError = 'Gagal memuat lokasi siswa: $error';
        locationStatus = 'Data lokasi tidak dapat dimuat';
      });
    }
  }

  @override
  void dispose() {
    _locationsRefreshTimer?.cancel();
    _settingsSub?.cancel();
    super.dispose();
  }

  Future<void> updateLocation() async {
    setState(() => loadingLocation = true);
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (!mounted) return;
      setState(() {
        loadingLocation = false;
        locationStatus = 'Layanan lokasi perangkat tidak aktif';
      });
      return;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (!mounted) return;
      setState(() {
        loadingLocation = false;
        locationStatus = 'Izin lokasi belum diberikan';
      });
      return;
    }
    final current = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
    if (!mounted) return;
    setState(() {
      position = current;
      loadingLocation = false;
      locationStatus = 'Lokasi diperbarui (${TimeOfDay.now().format(context)})';
    });
    _mapController.move(ll.LatLng(current.latitude, current.longitude), 16.0);
  }

  void _recenterSchool() => _mapController.move(
      ll.LatLng(geofence.latitude, geofence.longitude), 15.5);

  Future<void> _editGeofence() async {
    final schoolNameController = TextEditingController(
      text: geofence.schoolName == defaultSchoolName ? '' : geofence.schoolName,
    );
    final latitudeController =
        TextEditingController(text: geofence.latitude.toString());
    final longitudeController =
        TextEditingController(text: geofence.longitude.toString());
    final radiusController =
        TextEditingController(text: geofence.radiusMeters.toString());
    final passwordController = TextEditingController();

    try {
      final result = await showDialog<(GeofenceSettings, String)>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Atur radius sekolah'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: schoolNameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama sekolah',
                    hintText: 'Masukkan nama sekolah',
                  ),
                ),
                TextField(
                  controller: latitudeController,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  decoration: const InputDecoration(
                    labelText: 'Latitude',
                    hintText: '-5.3687',
                  ),
                ),
                TextField(
                  controller: longitudeController,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  decoration: const InputDecoration(
                    labelText: 'Longitude',
                    hintText: '105.2247',
                  ),
                ),
                TextField(
                  controller: radiusController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Radius aman (meter)',
                    hintText: '500',
                  ),
                ),
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Kata sandi Guru BK',
                    helperText: 'Verifikasi akun diperlukan untuk menyimpan.',
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Perubahan disimpan bersama dan digunakan oleh seluruh '
                  'perangkat yang terhubung.',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final latitude =
                    double.tryParse(latitudeController.text.trim());
                final longitude =
                    double.tryParse(longitudeController.text.trim());
                final radius = int.tryParse(radiusController.text.trim());
                final schoolName = schoolNameController.text.trim();
                if (schoolName.isEmpty ||
                    latitude == null ||
                    latitude < -90 ||
                    latitude > 90 ||
                    longitude == null ||
                    longitude < -180 ||
                    longitude > 180 ||
                    radius == null ||
                    radius < 1 ||
                    radius > 100000 ||
                    passwordController.text.isEmpty) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Isi nama sekolah, koordinat valid, radius 1–100.000 '
                        'meter, dan kata sandi Guru BK.',
                      ),
                    ),
                  );
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  (
                    GeofenceSettings(
                      latitude: latitude,
                      longitude: longitude,
                      radiusMeters: radius,
                      schoolName: schoolName,
                    ),
                    passwordController.text,
                  ),
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.maroon,
              ),
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
      if (result == null) return;
      final (settings, password) = result;
      final prefs = await SharedPreferences.getInstance();
      final identity = prefs.getString('presloc_identity') ?? '';
      if (identity.isEmpty) {
        throw StateError(
            'Identitas Guru BK tidak ditemukan. Silakan login ulang.');
      }
      await settings.save(identity: identity, password: password);
      if (!mounted) return;
      setState(() {
        geofence = settings;
        locationStatus = 'Radius dan titik sekolah diperbarui';
      });
      _mapController.move(
        ll.LatLng(settings.latitude, settings.longitude),
        15.5,
      );
      await _fetchLocations();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengaturan geofence berhasil disimpan')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan geofence: $error')),
      );
    } finally {
      latitudeController.dispose();
      longitudeController.dispose();
      radiusController.dispose();
      passwordController.dispose();
      schoolNameController.dispose();
    }
  }

  void _zoomIn() {
    final z = _mapController.camera.zoom;
    _mapController.move(_mapController.camera.center, (z + 1).clamp(3.0, 18.0));
  }

  void _zoomOut() {
    final z = _mapController.camera.zoom;
    _mapController.move(_mapController.camera.center, (z - 1).clamp(3.0, 18.0));
  }

  @override
  Widget build(BuildContext context) {
    final activeStudents = trackedStudents;
    final currentStudent = activeStudents.isEmpty
        ? null
        : activeStudents[selectedIndex.clamp(0, activeStudents.length - 1)];

    final studentName = currentStudent?['nama'] as String? ?? '';
    final studentInfo = currentStudent == null
        ? ''
        : '${currentStudent['kelas']} • NIS ${currentStudent['nis']}';
    final studentStatus = currentStudent?['status'] as String? ?? '';
    final studentInitials = currentStudent?['initials'] as String? ?? '';
    final distanceMeters = currentStudent?['jarak_meter'] as int? ?? 0;
    final isOutside =
        currentStudent != null && distanceMeters > geofence.radiusMeters;

    // Build marker list for all students
    final studentMarkers = activeStudents.asMap().entries.map((entry) {
      final i = entry.key;
      final s = entry.value;
      final lat = (s['latitude'] as num).toDouble();
      final lng = (s['longitude'] as num).toDouble();
      final dist = s['jarak_meter'] as int? ?? 0;
      final outside = dist > geofence.radiusMeters;
      final initials = s['initials'] as String? ?? '?';
      return Marker(
        point: ll.LatLng(lat, lng),
        width: 42,
        height: 42,
        child: GestureDetector(
          onTap: () => setState(() => selectedIndex = i),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: outside ? AppColors.red : AppColors.green,
              border: Border.all(
                color: i == selectedIndex ? Colors.white : Colors.transparent,
                width: 2.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: (outside ? AppColors.red : AppColors.green)
                      .withValues(alpha: 0.4),
                  blurRadius: 6,
                ),
              ],
            ),
            child: Center(
              child: Text(
                initials,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ),
      );
    }).toList();

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.maroonLight, AppColors.maroon],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  Icon(Icons.radar_rounded, color: Colors.white),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PANTAUAN LANGSUNG GPS',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Peta Radius Sekolah',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  // ── OpenStreetMap tile layer ──────────────────────────────
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: ll.LatLng(
                        geofence.latitude,
                        geofence.longitude,
                      ),
                      initialZoom: 15.2,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.presloc.schoolapp',
                      ),
                      CircleLayer(
                        circles: [
                          CircleMarker(
                            point: ll.LatLng(
                              geofence.latitude,
                              geofence.longitude,
                            ),
                            radius: geofence.radiusMeters.toDouble(),
                            useRadiusInMeter: true,
                            color: AppColors.maroon.withValues(alpha: 0.10),
                            borderColor: AppColors.maroon,
                            borderStrokeWidth: 2,
                          ),
                        ],
                      ),
                      // School pin
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: ll.LatLng(
                              geofence.latitude,
                              geofence.longitude,
                            ),
                            width: 44,
                            height: 44,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.maroon,
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        AppColors.maroon.withValues(alpha: 0.4),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.school_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Student markers
                      MarkerLayer(markers: studentMarkers),
                    ],
                  ),

                  // ── Radius chip (top-left) ───────────────────────────────
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Row(
                      children: [
                        Chip(
                          avatar: const Icon(Icons.radar,
                              size: 17, color: AppColors.maroon),
                          label: Text(
                            'Radius Aman: ${geofence.radiusMeters}m',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          backgroundColor: Colors.white,
                          side: BorderSide.none,
                          padding: EdgeInsets.zero,
                        ),
                        const SizedBox(width: 4),
                        Material(
                          color: Colors.white,
                          shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: 'Atur titik dan radius sekolah',
                            onPressed: _editGeofence,
                            icon: const Icon(
                              Icons.edit_location_alt_outlined,
                              color: AppColors.maroon,
                              size: 19,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── Control buttons (top-right) ──────────────────────────
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Column(
                      children: [
                        _MapControlButton(
                          icon: Icons.add,
                          tooltip: 'Zoom In',
                          onTap: _zoomIn,
                        ),
                        const SizedBox(height: 6),
                        _MapControlButton(
                          icon: Icons.remove,
                          tooltip: 'Zoom Out',
                          onTap: _zoomOut,
                        ),
                        const SizedBox(height: 6),
                        _MapControlButton(
                          icon: Icons.school_rounded,
                          tooltip: 'Ke Sekolah',
                          onTap: _recenterSchool,
                        ),
                        const SizedBox(height: 6),
                        _MapControlButton(
                          icon: Icons.my_location,
                          tooltip: 'Update GPS',
                          onTap: updateLocation,
                          loading: loadingLocation,
                        ),
                      ],
                    ),
                  ),

                  // ── Student info card (bottom) ───────────────────────────
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: currentStudent == null
                          ? Text(
                              locationsError ??
                                  'Belum ada data lokasi siswa yang aktif.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 19,
                                      backgroundColor: isOutside
                                          ? AppColors.redSoft
                                          : AppColors.greenSoft,
                                      child: Text(
                                        studentInitials,
                                        style: TextStyle(
                                          color: isOutside
                                              ? AppColors.red
                                              : AppColors.green,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            studentName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Text(
                                            studentInfo,
                                            style: const TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isOutside
                                            ? AppColors.redSoft
                                            : AppColors.greenSoft,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        studentStatus,
                                        style: TextStyle(
                                          color: isOutside
                                              ? AppColors.red
                                              : AppColors.green,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Jarak ke sekolah: $distanceMeters meter',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: isOutside
                                        ? AppColors.red
                                        : AppColors.green,
                                  ),
                                ),
                                Text(
                                  locationStatus,
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                                if (activeStudents.length > 1) ...[
                                  const SizedBox(height: 6),
                                  GestureDetector(
                                    onTap: () => setState(() {
                                      selectedIndex = (selectedIndex + 1) %
                                          activeStudents.length;
                                    }),
                                    child: Text(
                                      'Siswa lainnya \u203a (${activeStudents.length} total)',
                                      style: const TextStyle(
                                        color: AppColors.maroon,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

class _MapControlButton extends StatelessWidget {
  const _MapControlButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.loading = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 6,
          ),
        ],
      ),
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        onPressed: loading ? null : onTap,
        icon: loading
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.maroon,
                ),
              )
            : Icon(icon, size: 19, color: AppColors.maroon),
      ),
    );
  }
}

// ============================================================================
// 7. PERINGATAN LUAR RADIUS
// ============================================================================
class WarningPage extends StatefulWidget {
  const WarningPage({super.key});

  @override
  State<WarningPage> createState() => _WarningPageState();
}

class _WarningPageState extends State<WarningPage> {
  List<Map<String, dynamic>> warningList = [];
  bool loading = true;
  String? errorMessage;
  bool _isFetching = false;
  Timer? _warningsRefreshTimer;
  StreamSubscription? _settingsSub;

  @override
  void initState() {
    super.initState();
    _fetchWarnings(showLoading: true);
    _warningsRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _fetchWarnings(issueNotifications: false);
    });
  }

  Future<void> _fetchWarnings({
    bool issueNotifications = true,
    bool showLoading = false,
  }) async {
    if (_isFetching) return;
    _isFetching = true;
    if (mounted && showLoading) {
      setState(() {
        loading = true;
        errorMessage = null;
      });
    }
    try {
      final geofence =
          await GeofenceSettings.load().timeout(const Duration(seconds: 15));
      final results = await Future.wait([
        fetchGuruData('warnings').timeout(const Duration(seconds: 15)),
        fetchGuruData(
          'attendance_today',
          startDate: DateTime.now(),
        ).timeout(const Duration(seconds: 15)),
      ]);
      final locs = results[0] as List;
      final attendanceData = Map<String, dynamic>.from(results[1] as Map);
      final attendance = List<Map<String, dynamic>>.from(
        attendanceData['attendance'] as List,
      );
      final trackingStudentIds = attendance
          .where(isTrackingAttendanceToday)
          .map((row) => row['student_id'] as String)
          .toSet();
      final locationStudentIds = locs
          .map((location) => (location as Map)['student_id'] as String)
          .toSet();
      for (final studentId in locationStudentIds.difference(
        trackingStudentIds,
      )) {
        await cancelLocalNotification(id: studentId.hashCode);
      }

      final nowClock = DateTime.now();
      final timeStr = '${nowClock.hour.toString().padLeft(2, '0')}:'
          '${nowClock.minute.toString().padLeft(2, '0')}';
      final List<Map<String, dynamic>> items = [];
      final now = DateTime.now();

      for (final rawLocation in locs) {
        final l = Map<String, dynamic>.from(rawLocation as Map);
        final sid = l['student_id'] as String;
        if (!trackingStudentIds.contains(sid)) continue;
        final nama = l['nama'] as String? ?? 'Siswa';
        final kelas = l['kelas'] as String? ?? 'Kelas';
        final storedDistance = (l['jarak_meter'] as num?)?.toDouble() ?? 0;
        final latitude = (l['latitude'] as num?)?.toDouble();
        final longitude = (l['longitude'] as num?)?.toDouble();
        final dist = latitude == null || longitude == null
            ? storedDistance.round()
            : Geolocator.distanceBetween(
                latitude,
                longitude,
                geofence.latitude,
                geofence.longitude,
              ).round();
        final updatedAtStr = l['updated_at'] as String?;

        bool isCritical = false;
        String title = '';

        if (updatedAtStr != null && updatedAtStr.isNotEmpty) {
          final dt = DateTime.tryParse(updatedAtStr);
          if (dt != null) {
            final diffMinutes = now.difference(dt).inMinutes;
            if (diffMinutes >= 5) {
              title = 'Siswa tidak terpantau > 5 menit ($diffMinutes mnt)';
              isCritical = false;
            }
          }
        }

        if (dist > geofence.radiusMeters) {
          title = 'Siswa keluar area sekolah (${dist}m)';
          isCritical = true;
        }

        if (title.isNotEmpty) {
          items.add({
            'title': title,
            'subtitle': '$nama • $kelas',
            'time': timeStr,
            'isCritical': isCritical,
          });

          // Trigger push notifikasi lokal ke device
          if (issueNotifications) {
            showLocalNotification(
              id: sid.hashCode,
              title: isCritical
                  ? '⚠️ PERINGATAN: Siswa Keluar Radius!'
                  : '⚠️ PERINGATAN: Siswa Tidak Terpantau',
              body: '$nama ($kelas) - $title',
            );
          }
        }
      }

      if (!mounted) return;
      setState(() {
        warningList = items;
        loading = false;
        errorMessage = null;
      });

      _settingsSub ??= supabase
          .from('school_settings')
          .stream(primaryKey: ['id'])
          .eq('id', 1)
          .listen(
            (_) => _fetchWarnings(issueNotifications: false),
            onError: (Object error, StackTrace stackTrace) {
              debugPrint('Realtime school_settings peringatan gagal: $error');
            },
          );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        errorMessage = 'Gagal memuat peringatan: $error';
      });
    } finally {
      _isFetching = false;
    }
  }

  @override
  void dispose() {
    _warningsRefreshTimer?.cancel();
    _settingsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayItems = warningList.map((w) {
      return (
        w['title'] as String,
        w['subtitle'] as String,
        w['time'] as String,
        w['isCritical'] as bool,
      );
    }).toList();

    return SafeArea(
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: _TopHeader(
              subtitle: 'PRESENSI & BK',
              title: 'Peringatan Radius',
              initials: 'BK',
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                errorMessage!,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () => _fetchWarnings(
                                  issueNotifications: false,
                                  showLoading: true,
                                ),
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Coba lagi'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : displayItems.isEmpty
                        ? const Center(child: Text('Belum ada peringatan.'))
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            itemCount: displayItems.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, index) {
                              final item = displayItems[index];
                              final isCritical = item.$4;
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border(
                                    left: BorderSide(
                                      color: isCritical
                                          ? AppColors.red
                                          : AppColors.amber,
                                      width: 4,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: isCritical
                                          ? AppColors.redSoft
                                          : AppColors.amberSoft,
                                      child: Icon(
                                        isCritical
                                            ? Icons.warning_amber_rounded
                                            : Icons.location_off_outlined,
                                        color: isCritical
                                            ? AppColors.red
                                            : AppColors.amber,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.$1,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${item.$2} • ${item.$3}',
                                            style: const TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    FilledButton(
                                      onPressed: () {
                                        showModalBottomSheet<void>(
                                          context: context,
                                          shape: const RoundedRectangleBorder(
                                            borderRadius: BorderRadius.vertical(
                                              top: Radius.circular(20),
                                            ),
                                          ),
                                          builder: (_) => Padding(
                                            padding: const EdgeInsets.all(20),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  item.$1,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 16,
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                Text('${item.$2} • ${item.$3}'),
                                                const SizedBox(height: 12),
                                                const Text(
                                                  'Status: Memerlukan tindak lanjut Guru BK / wali kelas.',
                                                  style: TextStyle(
                                                      color:
                                                          AppColors.textMuted),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                      style: FilledButton.styleFrom(
                                        backgroundColor: isCritical
                                            ? AppColors.maroon
                                            : AppColors.maroonSoft,
                                        foregroundColor: isCritical
                                            ? Colors.white
                                            : AppColors.maroon,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        minimumSize: Size.zero,
                                      ),
                                      child: Text(
                                        isCritical ? 'DETAIL' : 'CEK',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// SHARED COMPONENTS (HEADER, BOTTOM BAR, PROFILE)
// ============================================================================
class _TopHeader extends StatelessWidget {
  const _TopHeader({
    required this.subtitle,
    required this.title,
    required this.initials,
    this.onLogout,
  });

  final String subtitle;
  final String title;
  final String initials;
  final VoidCallback? onLogout;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.maroon,
            borderRadius: BorderRadius.circular(11),
          ),
          child:
              const Icon(Icons.shield_rounded, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                subtitle,
                style: const TextStyle(
                  color: AppColors.maroon,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Tidak ada notifikasi baru')),
            );
          },
          icon: const Icon(Icons.notifications_none_rounded),
        ),
        if (onLogout != null)
          IconButton(
            tooltip: 'Keluar',
            onPressed: onLogout,
            icon: const Icon(Icons.logout_rounded),
          )
        else
          ValueListenableBuilder<ProfileDetails>(
            valueListenable: PreslocSession.profile,
            builder: (context, profile, _) {
              final nameInitials = profile.name
                  .trim()
                  .split(RegExp(r'\s+'))
                  .where((part) => part.isNotEmpty)
                  .take(2)
                  .map((part) => part[0])
                  .join()
                  .toUpperCase();
              return CircleAvatar(
                radius: 17,
                backgroundColor: AppColors.maroon,
                backgroundImage: profile.image.isEmpty
                    ? null
                    : MemoryImage(base64Decode(profile.image)),
                child: profile.image.isEmpty
                    ? Text(
                        nameInitials.isEmpty ? initials : nameInitials,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      )
                    : null,
              );
            },
          ),
      ],
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.index,
    required this.labels,
    required this.icons,
    required this.onTap,
    this.showOnlySelectedLabel = false,
  });

  final int index;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onTap;
  final bool showOnlySelectedLabel;

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: index,
      onDestinationSelected: onTap,
      backgroundColor: Colors.white,
      indicatorColor: AppColors.maroonSoft,
      labelBehavior: showOnlySelectedLabel
          ? NavigationDestinationLabelBehavior.onlyShowSelected
          : NavigationDestinationLabelBehavior.alwaysShow,
      destinations: List.generate(
        labels.length,
        (i) => NavigationDestination(
          icon: Icon(icons[i], color: AppColors.textMuted),
          selectedIcon: Icon(icons[i], color: AppColors.maroon),
          label: labels[i],
        ),
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.onLogout, this.role = 'Siswa'});

  final VoidCallback onLogout;
  final String role;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  String name = '';
  String subtitle = '';
  String identity = '';
  String profileImage = '';

  @override
  void initState() {
    super.initState();
    _loadProfileData();
  }

  Future<void> _loadProfileData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedName = prefs.getString('presloc_nama') ?? '';
    final savedIdentity = prefs.getString('presloc_identity') ?? '';
    final savedClass = prefs.getString('presloc_kelas') ?? '';
    var savedImage = prefs.getString('presloc_profile_image') ?? '';
    if (savedImage.isNotEmpty) {
      try {
        base64Decode(savedImage);
      } on FormatException {
        savedImage = '';
      }
    }
    PreslocSession.updateProfile(name: savedName, image: savedImage);
    if (!mounted) return;
    setState(() {
      name = savedName;
      identity = savedIdentity;
      subtitle = widget.role == 'Guru BK'
          ? 'Guru Bimbingan Konseling'
          : [
              if (savedClass.isNotEmpty) savedClass,
              if (savedIdentity.isNotEmpty) 'NIS $savedIdentity',
            ].join(' • ');
      profileImage = savedImage;
    });
  }

  Future<void> _showChangeNameDialog() async {
    final nameController = TextEditingController(text: name);
    final passwordController = TextEditingController();
    String? errorText;
    bool saving = false;

    final updatedName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Ubah Nama Profil'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Nama Guru BK'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Kata sandi saat ini'),
              ),
              if (errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  errorText!,
                  style: const TextStyle(color: AppColors.red, fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final newName = nameController.text.trim();
                      final password = passwordController.text;
                      if (newName.isEmpty || password.isEmpty) {
                        setDialogState(() {
                          errorText = 'Nama dan kata sandi wajib diisi.';
                        });
                        return;
                      }
                      setDialogState(() => saving = true);
                      try {
                        final result = await supabase.rpc(
                          'update_guru_display_name',
                          params: {
                            'p_identity': identity,
                            'p_current_password': password,
                            'p_new_name': newName,
                          },
                        ).timeout(supabaseRequestTimeout);
                        if (result is! Map ||
                            result['nama'] is! String ||
                            (result['nama'] as String).trim().isEmpty) {
                          throw const FormatException(
                            'Respons perubahan nama tidak valid.',
                          );
                        }
                        if (dialogContext.mounted) {
                          Navigator.pop(
                            dialogContext,
                            (result['nama'] as String).trim(),
                          );
                        }
                      } catch (error) {
                        setDialogState(() {
                          saving = false;
                          errorText = 'Gagal memperbarui nama: $error';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    nameController.dispose();
    passwordController.dispose();
    if (updatedName == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('presloc_nama', updatedName);
    PreslocSession.updateProfile(name: updatedName);
    if (!mounted) return;
    setState(() => name = updatedName);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: AppColors.green,
        content: Text('Nama profil berhasil diperbarui.'),
      ),
    );
  }

  void _showChangePasswordDialog() {
    final oldPw = TextEditingController();
    final newPw = TextEditingController();
    final confirmPw = TextEditingController();
    String? err;
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.lock_outline_rounded, color: AppColors.maroon),
                SizedBox(width: 10),
                Text('Ubah Kata Sandi',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: oldPw,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Kata Sandi Saat Ini',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: newPw,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Kata Sandi Baru',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmPw,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Konfirmasi Sandi Baru',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 10),
                    Text(err!,
                        style: const TextStyle(
                            color: AppColors.red, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.maroon,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final np = newPw.text.trim();
                        final cp = confirmPw.text.trim();
                        final op = oldPw.text;
                        if (op.isEmpty || np.isEmpty || cp.isEmpty) {
                          setDlgState(() => err = 'Semua field wajib diisi');
                          return;
                        }
                        if (np.length < 6) {
                          setDlgState(
                              () => err = 'Kata sandi baru minimal 6 karakter');
                          return;
                        }
                        if (np != cp) {
                          setDlgState(
                              () => err = 'Konfirmasi sandi tidak cocok');
                          return;
                        }
                        setDlgState(() => saving = true);
                        try {
                          await supabase.rpc(
                            'update_user_profile',
                            params: {
                              'p_identity': identity,
                              'p_current_password': op,
                              'p_new_password': np,
                              'p_profile_image': null,
                            },
                          ).timeout(supabaseRequestTimeout);
                          if (op == PreslocSession.password) {
                            PreslocSession.updatePassword(np);
                          }
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: AppColors.green,
                              content: Text('Kata sandi berhasil diperbarui!'),
                            ),
                          );
                        } catch (e) {
                          setDlgState(() {
                            saving = false;
                            err = 'Gagal menyimpan: $e';
                          });
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showAvatarPicker() async {
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 75,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (bytes.length > 512 * 1024) {
        throw StateError(
            'Ukuran foto terlalu besar. Pilih foto yang lebih kecil.');
      }
      await _saveProfileImage(base64Encode(bytes));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memilih foto profil: $error')),
      );
    }
  }

  Future<void> _saveProfileImage(String encodedImage) async {
    final passwordController = TextEditingController();
    String? errorText;
    bool saving = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Verifikasi perubahan foto'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Masukkan kata sandi akun untuk menyimpan foto.'),
              const SizedBox(height: 12),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Kata sandi saat ini',
                ),
              ),
              if (errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  errorText!,
                  style: const TextStyle(color: AppColors.red, fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (passwordController.text.isEmpty) {
                        setDialogState(() {
                          errorText = 'Kata sandi wajib diisi.';
                        });
                        return;
                      }
                      setDialogState(() => saving = true);
                      try {
                        await supabase.rpc(
                          'update_user_profile',
                          params: {
                            'p_identity': identity,
                            'p_current_password': passwordController.text,
                            'p_new_password': null,
                            'p_profile_image': encodedImage,
                          },
                        ).timeout(supabaseRequestTimeout);
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (error) {
                        setDialogState(() {
                          saving = false;
                          errorText = 'Gagal menyimpan foto: $error';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    passwordController.dispose();
    if (saved != true || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('presloc_profile_image', encodedImage);
    PreslocSession.updateProfile(image: encodedImage);
    if (!mounted) return;
    setState(() => profileImage = encodedImage);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: AppColors.green,
        content: Text('Foto profil berhasil diperbarui.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(' ')
        .map((p) => p.isNotEmpty ? p[0] : '')
        .take(2)
        .join()
        .toUpperCase();
    final displayName = name.isEmpty ? 'Nama belum tersedia' : name;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TopHeader(
              subtitle: 'AKUN PENGGUNA',
              title: 'Profil ${widget.role}',
              initials: initials.isEmpty ? 'P' : initials,
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: Column(
                children: [
                  Stack(
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: AppColors.maroon,
                        backgroundImage: profileImage.isEmpty
                            ? null
                            : MemoryImage(base64Decode(profileImage)),
                        child: profileImage.isEmpty
                            ? Text(
                                initials.isEmpty ? 'P' : initials,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22,
                                ),
                              )
                            : null,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: GestureDetector(
                          onTap: _showAvatarPicker,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: AppColors.maroon,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.edit,
                                size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    displayName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                        color: AppColors.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 18),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  if (widget.role == 'Guru BK')
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.badge_outlined,
                            color: AppColors.maroon),
                        title: const Text(
                          'Ubah Nama',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text('Perbarui nama yang ditampilkan'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _showChangeNameDialog,
                      ),
                    ),
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.add_a_photo_outlined,
                          color: AppColors.maroon),
                      title: const Text(
                        'Ganti Foto Profil',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text('Pilih foto dari perangkat'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _showAvatarPicker,
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.lock_reset_rounded,
                          color: AppColors.maroon),
                      title: const Text(
                        'Ganti Kata Sandi',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle:
                          const Text('Perbarui keamanan kata sandi akun Anda'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _showChangePasswordDialog,
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                onPressed: widget.onLogout,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.maroon,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Keluar dari Akun'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 8. KELOLA DATA SISWA (CRUD + IMPORT EXCEL XLSX)
// ============================================================================
class ManageStudentsPage extends StatefulWidget {
  const ManageStudentsPage({super.key});

  @override
  State<ManageStudentsPage> createState() => _ManageStudentsPageState();
}

class _ManageStudentsPageState extends State<ManageStudentsPage> {
  List<Map<String, dynamic>> students = [];
  bool loading = true;
  String? errorMessage;
  String query = '';
  final TextEditingController searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchStudents();
  }

  @override
  void dispose() {
    searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchStudents() async {
    setState(() => loading = true);
    try {
      final res = await fetchGuruData('students');
      if (!mounted) return;
      setState(() {
        students = List<Map<String, dynamic>>.from(res as List);
        loading = false;
        errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        errorMessage = 'Data siswa gagal dimuat: $error';
      });
    }
  }

  void _showAddEditDialog([Map<String, dynamic>? student]) {
    final isEdit = student != null;
    final nameCtrl = TextEditingController(text: student?['nama'] ?? '');
    final nisCtrl = TextEditingController(text: student?['nis_or_email'] ?? '');
    final classCtrl = TextEditingController(text: student?['kelas'] ?? '');
    String? err;
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                Icon(
                  isEdit ? Icons.edit_note_rounded : Icons.person_add_rounded,
                  color: AppColors.maroon,
                ),
                const SizedBox(width: 10),
                Text(
                  isEdit ? 'Ubah Data Siswa' : 'Tambah Siswa Baru',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isEdit)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppColors.maroonSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline,
                              size: 16, color: AppColors.maroon),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Password akun otomatis default: 123456 (Siswa wajib ubah saat login)',
                              style: TextStyle(
                                  fontSize: 11, color: AppColors.maroon),
                            ),
                          ),
                        ],
                      ),
                    ),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nama Lengkap Siswa',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nisCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nomor Induk Siswa (NIS)',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: classCtrl,
                    decoration: InputDecoration(
                      labelText: 'Kelas (contoh: XII MIPA 1)',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 10),
                    Text(err!,
                        style: const TextStyle(
                            color: AppColors.red, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.maroon,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final nama = nameCtrl.text.trim();
                        final nis = nisCtrl.text.trim();
                        final kelas = classCtrl.text.trim();

                        if (nama.isEmpty || nis.isEmpty) {
                          setDlgState(() => err = 'Nama dan NIS wajib diisi');
                          return;
                        }

                        setDlgState(() => saving = true);
                        try {
                          if (isEdit) {
                            await runGuruAction(
                              'student_update',
                              studentId: student['id'] as String,
                              nama: nama,
                              nis: nis,
                              kelas: kelas.isEmpty ? 'Umum' : kelas,
                            );
                          } else {
                            await runGuruAction(
                              'student_create',
                              nama: nama,
                              nis: nis,
                              kelas: kelas.isEmpty ? 'Umum' : kelas,
                            );
                          }
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          _fetchStudents();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.green,
                              content: Text(
                                isEdit
                                    ? 'Data siswa berhasil diperbarui'
                                    : 'Siswa baru berhasil ditambahkan (Password: 123456)',
                              ),
                            ),
                          );
                        } catch (e) {
                          setDlgState(() {
                            saving = false;
                            err = 'Gagal menyimpan: $e';
                          });
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Text(isEdit ? 'Perbarui' : 'Simpan'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _deleteStudent(Map<String, dynamic> student) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Siswa?'),
        content: Text(
            'Apakah Anda yakin ingin menghapus "${student['nama']}" (NIS: ${student['nis_or_email']})?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await runGuruAction(
                  'student_delete',
                  studentId: student['id'] as String,
                );
                _fetchStudents();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Siswa berhasil dihapus')),
                );
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Gagal menghapus: $e')),
                );
              }
            },
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }

  Future<void> _importExcel() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final fileBytes = result.files.first.bytes;
      if (fileBytes == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal membaca file excel')),
        );
        return;
      }

      final excel = xl.Excel.decodeBytes(fileBytes);
      final importedRows = <Map<String, String>>[];

      for (final table in excel.tables.keys) {
        final rows = excel.tables[table]?.rows ?? [];
        if (rows.length <= 1) continue;

        // Asumsi baris 0 adalah Header: [Nama, NIS, Kelas]
        for (int i = 1; i < rows.length; i++) {
          final row = rows[i];
          if (row.isEmpty) continue;

          final nama =
              row.isNotEmpty ? row[0]?.value?.toString().trim() ?? '' : '';
          final nis =
              row.length > 1 ? row[1]?.value?.toString().trim() ?? '' : '';
          final kelas = row.length > 2
              ? row[2]?.value?.toString().trim() ?? 'Umum'
              : 'Umum';

          if (nama.isNotEmpty && nis.isNotEmpty) {
            importedRows.add({
              'nama': nama,
              'nis': nis,
              'kelas': kelas,
            });
          }
        }
      }

      final importResult = await runGuruAction(
        'student_import',
        rows: importedRows,
      ) as Map;
      final imported = (importResult['imported'] as num?)?.toInt() ?? 0;
      if (!mounted) return;
      _fetchStudents();
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: AppColors.green),
              SizedBox(width: 8),
              Text('Import Berhasil'),
            ],
          ),
          content: Text(
            'Berhasil mengimpor $imported data siswa ke sistem.\nSemua akun memiliki password bawaan: 123456.',
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.maroon),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Terjadi kesalahan saat import: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = students.where((s) {
      final name = (s['nama'] as String? ?? '').toLowerCase();
      final nis = (s['nis_or_email'] as String? ?? '').toLowerCase();
      final kelas = (s['kelas'] as String? ?? '').toLowerCase();
      final q = query.toLowerCase();
      return name.contains(q) || nis.contains(q) || kelas.contains(q);
    }).toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ADMINISTRASI SISWA',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                      ),
                      Text(
                        'Kelola Data Siswa',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textDark,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Import Excel (.xlsx)',
                  icon: const Icon(Icons.file_upload_outlined,
                      color: AppColors.maroon),
                  onPressed: _importExcel,
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  tooltip: 'Tambah Siswa Manual',
                  style:
                      IconButton.styleFrom(backgroundColor: AppColors.maroon),
                  icon: const Icon(Icons.add, color: Colors.white),
                  onPressed: () => _showAddEditDialog(),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Card Banner Info Excel
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.table_chart_rounded,
                        color: AppColors.green, size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Format Excel (.xlsx / .xls)',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                        Text(
                          'Kolom 1: Nama, Kolom 2: NIS, Kolom 3: Kelas',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 0),
                      side: const BorderSide(color: AppColors.maroon),
                    ),
                    onPressed: _importExcel,
                    child: const Text('Import',
                        style: TextStyle(
                            color: AppColors.maroon,
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Search bar
            TextField(
              controller: searchCtrl,
              onChanged: (val) => setState(() => query = val),
              decoration: InputDecoration(
                hintText: 'Cari nama, NIS, atau kelas...',
                prefixIcon:
                    const Icon(Icons.search, color: AppColors.textMuted),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Daftar Siswa
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : errorMessage != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              errorMessage!,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.group_off_outlined,
                                      size: 48, color: AppColors.textMuted),
                                  const SizedBox(height: 10),
                                  Text(
                                    query.isEmpty
                                        ? 'Belum ada data siswa di database'
                                        : 'Siswa tidak ditemukan',
                                    style: const TextStyle(
                                        color: AppColors.textMuted),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, i) {
                                final s = filtered[i];
                                final nama = s['nama'] as String? ?? 'Siswa';
                                final nis = s['nis_or_email'] as String? ?? '-';
                                final kelas = s['kelas'] as String? ?? '-';
                                final initials = nama
                                    .trim()
                                    .split(' ')
                                    .map((p) => p.isNotEmpty ? p[0] : '')
                                    .take(2)
                                    .join();

                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 20,
                                        backgroundColor: AppColors.maroonSoft,
                                        child: Text(
                                          initials.isEmpty ? 'S' : initials,
                                          style: const TextStyle(
                                            color: AppColors.maroon,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              nama,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14,
                                              ),
                                            ),
                                            Text(
                                              '$kelas • NIS $nis',
                                              style: const TextStyle(
                                                color: AppColors.textMuted,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined,
                                            size: 19, color: AppColors.maroon),
                                        tooltip: 'Edit Siswa',
                                        onPressed: () => _showAddEditDialog(s),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            size: 19, color: AppColors.red),
                                        tooltip: 'Hapus Siswa',
                                        onPressed: () => _deleteStudent(s),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
