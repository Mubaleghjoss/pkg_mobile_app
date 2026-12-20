import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_hubs.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/core/api_config.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/gamifikasi/application/gamifikasi_providers.dart';
import 'package:pkgenerus_app/features/gamifikasi/data/gamifikasi_models.dart';
import 'package:pkgenerus_app/features/gamifikasi/presentation/streak_card.dart';

void main() {
  test('tujuan utama Admin, Pamong, Siswa dan Ortu sesuai urutan', () {
    expect(_paths(_auth(role: 'admin')), ['/', '/presensi', '/tugas', '/siswa']);
    expect(
      _paths(_auth(role: 'teacher', permissions: ['view_attendance', 'view_students'])),
      ['/', '/presensi', '/verifikasi', '/kelas'],
    );
    expect(_paths(_auth(actor: AuthActor.siswa)), ['/tugas', '/belajar', '/quran']);
    expect(_paths(_auth(actor: AuthActor.ortu)), [
      '/monitoring',
      NavigationPolicy.parentProfilePath,
    ]);
  });

  test('akses tab orang tua, detail pantauan, dan rute tulis', () {
    final parent = NavigationPolicy(_auth(actor: AuthActor.ortu));
    expect(parent.redirectAuthenticated('/profil'), NavigationPolicy.parentProfilePath);
    for (final path in ['/tugas', '/tugas/riwayat', '/quran', '/kalender', '/profil/password']) {
      expect(parent.redirectAuthenticated(path), isNull, reason: path);
    }
    for (final path in ['/chat', '/quran/baru', '/quran/tracer', '/siswa/42', '/presensi/42/edit', '/presensi-wajah', '/arcade']) {
      expect(parent.redirectAuthenticated(path), '/monitoring', reason: path);
    }
    for (final actor in [AuthActor.siswa, AuthActor.staff]) {
      final policy = NavigationPolicy(_auth(actor: actor));
      expect(policy.redirectAuthenticated('/monitoring'), policy.home);
      expect(policy.redirectAuthenticated(NavigationPolicy.parentProfilePath), '/profil');
      expect(policy.redirectAuthenticated('/profil'), isNull);
      expect(policy.redirectAuthenticated('/chat'), isNull);
    }
  });

  test('hanya raw role admin dari aktor staff dapat membuka Master Tugas', () {
    for (final (role, expected) in <(String?, StaffRole)>[
      ('admin', StaffRole.admin),
      ('teacher', StaffRole.pamong),
      ('pkg_manager', StaffRole.pkgManager),
      ('guru', StaffRole.guru),
      (null, StaffRole.other),
    ]) {
      final auth = _auth(role: role, permissions: ['*']);
      final policy = NavigationPolicy(auth);
      expect(StaffRole.of(auth.session), expected);
      expect(
        policy.redirectAuthenticated('/tugas/master'),
        role == 'admin' ? isNull : role == 'guru' ? '/kbm' : '/',
      );
      expect(policy.redirectAuthenticated('/tugas'),
          role == 'admin' ? null : role == 'guru' ? '/kbm' : '/verifikasi');
    }
    for (final actor in [AuthActor.siswa, AuthActor.ortu]) {
      final policy = NavigationPolicy(_auth(actor: actor, role: 'admin'));
      expect(policy.isAdmin, isFalse);
      expect(policy.redirectAuthenticated('/tugas/master'), policy.home);
      expect(policy.redirectAuthenticated('/verifikasi'), policy.home);
    }
  });

  testWidgets('hub Tugas admin memuat doa, verifikasi dan master', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AdminTasksHub())));
    final links = tester.widgetList<NavigationLink>(find.byType(NavigationLink));
    expect(links.map((link) => link.label), ['Doa', 'Perlu Verifikasi', 'Master Tugas']);
    expect(links.map((link) => link.path), ['/doa', '/verifikasi', '/tugas/master']);
  });

  testWidgets('Belajar mengelompokkan Materi, Karakter dan Kalender siswa', (tester) async {
    await _show(tester, const LearningHub(), _auth(actor: AuthActor.siswa));
    final links = tester.widgetList<NavigationLink>(find.byType(NavigationLink));
    expect(links.map((link) => link.path), ['/doa', '/materi?group=PKG', '/materi?group=PPG', '/karakter', '/kalender']);
  });

  testWidgets('Pencapaian siswa mengelompokkan game dan penghargaan', (tester) async {
    await _show(tester, const AchievementsHub(), _auth(actor: AuthActor.siswa));
    final links = tester.widgetList<NavigationLink>(find.byType(NavigationLink));
    expect(links.map((link) => link.path), ['/pencapaian/pkg', '/poin', '/badge', '/game', '/arcade', '/petualangan']);
    await tester.scrollUntilVisible(find.text('Streak harian'), 150);
    expect(find.text('2 badge'), findsOneWidget);
  });

  testWidgets('Pencapaian orang tua menautkan PKG tanpa mengubah menu lama', (tester) async {
    await _show(tester, const AchievementsHub(), _auth(actor: AuthActor.ortu));
    final links = tester.widgetList<NavigationLink>(find.byType(NavigationLink));
    expect(links.map((link) => link.path), ['/pencapaian/pkg', '/poin', '/badge', '/game', '/petualangan']);
    expect(NavigationPolicy(_auth(actor: AuthActor.ortu)).redirectAuthenticated('/pencapaian/pkg'), isNull);
    expect(NavigationPolicy(_auth(role: 'admin')).redirectAuthenticated('/pencapaian/pkg'), '/');
    await tester.scrollUntilVisible(find.text('Streak anak'), 150);
    expect(find.text('2 badge'), findsOneWidget);
  });

  testWidgets('Staf tidak mendapat kartu streak di hub', (tester) async {
    final auth = _auth(role: 'admin');
    await _show(tester, const AchievementsHub(), auth);
    expect(find.byType(StreakCard), findsNothing);
    expect(NavigationPolicy(auth).redirectAuthenticated('/pencapaian'), '/');
  });

  test('ApiConfig.webUrl memakai base URL aplikasi untuk halaman web', () {
    expect(ApiConfig.webUrl('/game-29-karakter'), '${ApiConfig.baseUrl}/game-29-karakter');
    expect(ApiConfig.webUrl('mobile-bridge/abc'), '${ApiConfig.baseUrl}/mobile-bridge/abc');
    const external = 'https://contoh.test/x';
    expect(ApiConfig.webUrl(external), ApiConfig.staging ? '' : external);
    if (ApiConfig.staging) {
      const allowed = 'https://staging.pkgenerus.my.id/x';
      expect(ApiConfig.webUrl(allowed), allowed);
      expect(ApiConfig.webUrl('https://pkgenerus.my.id/x'), '');
    }
  });
}

Iterable<String> _paths(AuthState auth) =>
    NavigationPolicy(auth).destinations.map((destination) => destination.path);

AuthState _auth({
  AuthActor actor = AuthActor.staff,
  String? role,
  List<String> permissions = const [],
}) => AuthState(
  status: AuthStatus.authenticated,
  session: AuthSession(
    token: 'test', expiresAt: null, username: 'tester',
    role: role, permissions: permissions, actor: actor,
  ),
);

Future<void> _show(WidgetTester tester, Widget hub, AuthState auth) =>
    tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => _FakeAuth(auth)),
        gamifikasiRingkasanProvider.overrideWith((ref) async =>
            GamifikasiRingkasan.fromJson({'streak': {'kehadiran': 3}, 'total_badge': 2})),
      ],
      child: MaterialApp(home: Scaffold(body: hub)),
    )).then((_) => tester.pumpAndSettle());

class _FakeAuth extends AuthController {
  _FakeAuth(this.auth);
  final AuthState auth;

  @override
  AuthState build() => auth;
}
