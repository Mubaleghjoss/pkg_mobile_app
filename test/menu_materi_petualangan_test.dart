import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_hubs.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/core/api_config.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';

void main() {
  test('tujuan utama Admin, Pamong, Siswa dan Ortu sesuai urutan', () {
    expect(_paths(_auth(role: 'admin')), ['/', '/presensi', '/tugas', '/siswa']);
    expect(_paths(_auth(role: 'teacher', permissions: ['view_attendance', 'view_students'])), ['/', '/presensi', '/verifikasi', '/kelas']);
    expect(_paths(_auth(actor: AuthActor.siswa)), ['/tugas', '/belajar', '/quran']);
    expect(_paths(_auth(actor: AuthActor.ortu)), ['/monitoring']);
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
      expect(policy.redirectAuthenticated('/tugas/master'), role == 'admin' ? isNull : '/');
      expect(policy.redirectAuthenticated('/tugas'), role == 'admin' ? null : '/verifikasi');
    }
    for (final actor in [AuthActor.siswa, AuthActor.ortu]) {
      final policy = NavigationPolicy(_auth(actor: actor, role: 'admin'));
      expect(policy.isAdmin, isFalse);
      expect(policy.redirectAuthenticated('/tugas/master'), policy.home);
      expect(policy.redirectAuthenticated('/verifikasi'), policy.home);
    }
  });

  testWidgets('hub Tugas admin hanya memuat verifikasi dan master', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AdminTasksHub())));
    final links = tester.widgetList<NavigationLink>(find.byType(NavigationLink));
    expect(links.map((link) => link.label), ['Perlu Verifikasi', 'Master Tugas']);
    expect(links.map((link) => link.path), ['/verifikasi', '/tugas/master']);
  });

  testWidgets('Belajar mengelompokkan Materi, Karakter dan Kalender siswa', (tester) async {
    await _show(tester, const LearningHub(), _auth(actor: AuthActor.siswa));
    final links = tester.widgetList<NavigationLink>(find.byType(NavigationLink));
    expect(links.map((link) => link.path), ['/materi', '/karakter', '/kalender']);
  });

  testWidgets('Pencapaian siswa mengelompokkan game dan penghargaan', (tester) async {
    await _show(tester, const AchievementsHub(), _auth(actor: AuthActor.siswa));
    final links = tester.widgetList<NavigationLink>(find.byType(NavigationLink));
    expect(links.map((link) => link.path), ['/poin', '/badge', '/game', '/arcade', '/petualangan']);
  });

  test('ApiConfig.webUrl memakai base URL aplikasi untuk halaman web', () {
    expect(ApiConfig.webUrl('/game-29-karakter'), '${ApiConfig.baseUrl}/game-29-karakter');
    expect(ApiConfig.webUrl('mobile-bridge/abc'), '${ApiConfig.baseUrl}/mobile-bridge/abc');
    expect(ApiConfig.webUrl('https://contoh.test/x'), 'https://contoh.test/x');
  });
}

Iterable<String> _paths(AuthState auth) => NavigationPolicy(auth).destinations.map((destination) => destination.path);

AuthState _auth({AuthActor actor = AuthActor.staff, String? role, List<String> permissions = const []}) => AuthState(
  status: AuthStatus.authenticated,
  session: AuthSession(token: 'test', expiresAt: null, username: 'tester', role: role, permissions: permissions, actor: actor),
);

Future<void> _show(WidgetTester tester, Widget hub, AuthState auth) => tester.pumpWidget(ProviderScope(
  overrides: [authControllerProvider.overrideWith(() => _FakeAuth(auth))],
  child: MaterialApp(home: Scaffold(body: hub)),
));

class _FakeAuth extends AuthController {
  _FakeAuth(this.auth);
  final AuthState auth;

  @override
  AuthState build() => auth;
}
