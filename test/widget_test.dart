import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PreslocSession.clear();
  });

  test('Geofence settings persist across loads', () async {
    const settings = GeofenceSettings(
      latitude: -6.2,
      longitude: 106.8,
      radiusMeters: 750,
      schoolName: 'SMK Nusantara',
    );

    await settings.cacheLocally();
    final loaded = await GeofenceSettings.load();

    expect(loaded.latitude, -6.2);
    expect(loaded.longitude, 106.8);
    expect(loaded.radiusMeters, 750);
    expect(loaded.schoolName, 'SMK Nusantara');
  });

  test('Attendance is checked out only when a departure time is recorded', () {
    expect(hasCheckedOutToday({'jam_pulang': '15:30'}), isTrue);
    expect(hasCheckedOutToday({'jam_pulang': null}), isFalse);
    expect(hasCheckedOutToday({'jam_pulang': ''}), isFalse);
  });

  test('Live tracking requires an arrival and no departure', () {
    expect(
      isTrackingAttendanceToday({'jam_masuk': '07:00', 'jam_pulang': ''}),
      isTrue,
    );
    expect(
      isTrackingAttendanceToday({'jam_masuk': '', 'jam_pulang': ''}),
      isFalse,
    );
    expect(
      isTrackingAttendanceToday({'jam_masuk': '07:00', 'jam_pulang': '15:00'}),
      isFalse,
    );
  });

  test('QR scanner accepts only server-token payloads', () {
    const token = '6ba7b810-9dad-41d1-80b4-00c04fd430c8';
    expect(extractQrToken('PRESLOC|$token'), token);
    expect(extractQrToken('PRESLOC|123456|1764740000000'), isNull);
    expect(extractQrToken('PRESLOC|not-a-token'), isNull);
    expect(extractQrToken('OTHER|$token'), isNull);
  });

  testWidgets('Login uses one automatic-role action without demo accounts',
      (tester) async {
    await tester.pumpWidget(const PreslocApp());
    await tester.pumpAndSettle();

    expect(find.text('Absensi & Lokasi Siswa'), findsOneWidget);
    expect(find.text('Masuk ke Sistem'), findsOneWidget);
    expect(find.text('Peran dikenali otomatis'), findsOneWidget);
    expect(find.text('Info Akun?'), findsNothing);
    expect(find.text('Guru BK'), findsNothing);

    await tester.enterText(
        find.byType(TextField).at(0), 'akun-tidak-terdaftar');
    await tester.enterText(
        find.byType(TextField).at(1), 'password-tidak-valid');
    await tester.ensureVisible(find.text('MASUK'));
    await tester.tap(find.text('MASUK'));
    await tester.pumpAndSettle();

    expect(
        find.textContaining('Tidak dapat menghubungi server'), findsOneWidget);
    expect(find.text('Pantauan Siswa'), findsNothing);
  });

  testWidgets('Student navigation only shows personal attendance',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'presloc_role': 'Siswa',
      'presloc_user_id': '',
    });
    await tester.pumpWidget(const MaterialApp(home: StudentShell()));
    await tester.pumpAndSettle();

    final navigationBar = tester.widget<NavigationBar>(
      find.byType(NavigationBar),
    );
    expect(
      navigationBar.labelBehavior,
      NavigationDestinationLabelBehavior.alwaysShow,
    );
    expect(find.text('Peta Area'), findsNothing);
    expect(find.text('Presensi Saya'), findsOneWidget);

    await tester.tap(find.text('Presensi Saya'));
    await tester.pumpAndSettle();

    expect(
      find.text('Belum ada riwayat presensi untuk akun ini.'),
      findsOneWidget,
    );
    expect(find.text('Dina Novita'), findsNothing);
    expect(find.text('Bagas Pratama'), findsNothing);
  });

  testWidgets('Guru navigation only shows the selected destination label',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: GuruShell()));
    await tester.pump();

    final navigationBar = tester.widget<NavigationBar>(
      find.byType(NavigationBar),
    );
    expect(
      navigationBar.labelBehavior,
      NavigationDestinationLabelBehavior.onlyShowSelected,
    );
    expect(navigationBar.destinations, hasLength(7));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Student attendance shows retry when session is unavailable',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'presloc_user_id': 'student-id',
    });
    PreslocSession.clear();

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StudentAttendancePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Silakan masuk kembali'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('Student home reflects profile updates without relogin',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'presloc_nama': 'Nama Awal',
      'presloc_identity': '12345',
    });
    PreslocSession.updateProfile(name: 'Nama Awal');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StudentHomePage(onLogout: () {})),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Halo, Nama Awal'), findsOneWidget);

    PreslocSession.updateProfile(name: 'Nama Terbaru');
    await tester.pump();

    expect(find.text('Halo, Nama Terbaru'), findsOneWidget);
  });

  testWidgets('Cached role without in-memory credentials requires login',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'presloc_role': 'Guru BK',
      'presloc_identity': 'guru@sekolah.sch.id',
    });
    PreslocSession.clear();

    await tester.pumpWidget(const PreslocApp());
    await tester.pumpAndSettle();

    expect(find.text('Masuk ke Sistem'), findsOneWidget);
    expect(find.text('Pantauan BK'), findsNothing);
  });

  testWidgets('Warning page shows an error instead of infinite loading',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: WarningPage())),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('Guru BK profile provides photo and password controls',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'presloc_nama': 'Guru Konseling',
      'presloc_identity': 'bk@sekolah.id',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfilePage(onLogout: () {}, role: 'Guru BK'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Guru Konseling'), findsOneWidget);
    expect(find.text('Ubah Nama'), findsOneWidget);
    expect(find.text('Ganti Foto Profil'), findsOneWidget);
    expect(find.text('Ganti Kata Sandi'), findsOneWidget);
    expect(find.text('Ibu Dra. Siti Rahayu'), findsNothing);

    await tester.tap(find.text('Ubah Nama'));
    await tester.pumpAndSettle();

    expect(find.text('Ubah Nama Profil'), findsOneWidget);
    expect(find.text('Nama Guru BK'), findsOneWidget);
    expect(find.text('Kata sandi saat ini'), findsOneWidget);
  });
}
