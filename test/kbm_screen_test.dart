import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/kbm/kbm_screen.dart';

class _Auth extends AuthController {
  _Auth(this.user);
  final AuthSession user;
  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated, session: user);
}

void main() {
  const id = '12345678-1234-1234-1234-123456789012';
  const lesson = {'id': id, 'date': '2027-01-01', 'semester': 2, 'start_time': '19:30',
    'end_time': '21:00', 'teacher': 'Pengajar', 'rombel': 'smp', 'targets': [], 'can_submit': true};
  late List<RequestOptions> sent;
  Future<void> mount(WidgetTester tester, String role, {bool locked = false, bool preplan = false, bool linked = false}) async {
    const target = {'grade': 'smp_7', 'pos': 'quran', 'key': 'k', 'title': 'Mad'};
    final row = <String, dynamic>{...lesson, if (preplan) 'can_submit': false,
      if (linked) ...{'targets': [target], 'positions': [for (final p in ['quran','hadits','other'])
        {'pos': p, 'minutes': 30, 'review_grades': p == 'quran' ? [] : ['smp_7']} ]}};
    final user = AuthSession(token: 'test', expiresAt: null, username: 'user', role: role,
        actor: AuthActor.parse(role), permissions: const [], mustChangePassword: locked);
    final store = MemorySessionStore();
    await store.write(user);
    sent = [];
    final dio = ApiClientFactory(sessionStore: store).dio;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      sent.add(o);
      final data = switch (o.path) {
        '/kbm/sessions' || '/kbm/schedule' => [row],
        '/kbm/sessions/$id/room' || '/kbm/sessions/$id/progress' => <String,dynamic>{
          'can_write': true, 'targets': [target], 'students': [<String,dynamic>{'student': 's', 'name': 'Ayu',
            'grade': 'smp_7', 'ratings': [<String,dynamic>{'target': 'k', 'rating': 3}]}],
        },
        '/kbm/sessions/$id' => row,
        '/kbm/drafts/$id' => {'id': id, 'status': 'draft', 'publishable': true, 'semester': 2,
          'start_time': '19:30', 'excluded_dates': [], 'sessions': [lesson], 'gaps': []},
        '/kbm/drafts/$id/publish' => {'status': 'published', 'id': id},
        _ => o.data,
      };
      h.resolve(Response(requestOptions: o, statusCode: 200, data: {'data': data}));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      authControllerProvider.overrideWith(() => _Auth(user)),
      sessionStoreProvider.overrideWithValue(store), dioProvider.overrideWithValue(dio),
    ], child: const MaterialApp(home: KbmScreen())));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('shared calendar never opens a room', (tester) async {
    await mount(tester, 'guru', linked: true);
    await tap(tester, find.text('Semua jadwal'));
    await tap(tester, find.textContaining('Pengajar'));
    expect(sent.map((o) => o.path), ['/kbm/sessions', '/kbm/schedule']);
  });

  testWidgets('Guru selects one fresh rating then verifies and refreshes', (tester) async {
    await mount(tester, 'guru', linked: true);
    await tap(tester, find.textContaining('Pengajar'));
    expect(find.textContaining('20:30–21:00 WIB'), findsOneWidget);
    await tap(tester, find.textContaining('Ayu'));
    expect(find.text('Verifikasi & simpan'), findsNothing);
    await tap(tester, find.text('4'));
    expect(sent.every((o) => o.method == 'GET'), isTrue);
    await tap(tester, find.text('Verifikasi & simpan'));
    expect(sent.where((o) => o.method == 'PUT').single.data, {'action': 'assessment',
      'student': 's', 'target': 'k', 'verified': true, 'rating': 4});
    expect(sent.last.method, 'GET');
    expect(find.text('Verifikasi & simpan'), findsNothing);
  });

  for (final role in ['siswa', 'teacher', 'admin']) {
    testWidgets('$role progress stays read only', (tester) async {
      await mount(tester, role, linked: true);
      await tap(tester, find.textContaining('Pengajar'));
      if (role != 'siswa') await tap(tester, find.textContaining('Ayu'));
      expect(find.text('Nilai sesi ini: 3/5'), findsOneWidget);
      expect(find.text('Hapus'), findsNothing);
      expect(sent.last.path, '/kbm/sessions/$id/progress');
    });
  }

  testWidgets('locked Guru sees only password and logout', (tester) async {
    await mount(tester, 'guru', locked: true);
    expect(find.text('Ganti password'), findsOneWidget);
    expect(find.byTooltip('Keluar'), findsOneWidget);
    expect(find.byTooltip('Perpanjang sesi'), findsNothing);
    expect(sent, isEmpty);
  });

  testWidgets('published preplan keeps teacher visible without assuming practice or enabling submissions', (tester) async {
    await mount(tester, 'guru', preplan: true);
    await tap(tester, find.textContaining('Pengajar'));
    expect(find.textContaining('Guru: Pengajar'), findsOneWidget);
    expect(find.text('Belum ada target materi untuk sesi ini.'), findsOneWidget);
    expect(find.text('Pengulangan / latihan'), findsNothing);
    expect(find.text('Simpan jurnal'), findsNothing);
    expect(sent.map((o) => o.method), ['GET', 'GET']);
  });

  testWidgets('student opens assigned lesson and updates own journal', (tester) async {
    await mount(tester, 'siswa');
    await tap(tester, find.textContaining('Pengajar'));
    await tester.enterText(find.byType(TextFormField), 'Belajar');
    await tap(tester, find.text('Simpan jurnal'));
    expect(sent.last.data, {'reflection': 'Belajar'});
    await tester.enterText(find.byType(TextFormField), 'Latihan');
    await tap(tester, find.text('Perbarui jurnal'));
    expect(sent.last.data, {'reflection': 'Latihan'});
  });

  testWidgets('admin reviews UUID snapshot before publishing', (tester) async {
    await mount(tester, 'admin');
    await tap(tester, find.text('Rencanakan semester'));
    await tester.scrollUntilVisible(find.byType(TextField), 200);
    await tester.enterText(find.byType(TextField), id);
    await tap(tester, find.text('Buka kembali draf'));
    expect(sent.last.path, '/kbm/drafts/$id');
    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pumpAndSettle();
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.text('Konfirmasi terbitkan semester 2'));
    expect(sent.last.data, {'confirm': true});
    expect(find.text('Jadwal sudah diterbitkan'), findsOneWidget);
  });
}
