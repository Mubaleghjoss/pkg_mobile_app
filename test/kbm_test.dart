import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/auth/data/auth_repository.dart';
import 'package:pkgenerus_app/features/kbm/kbm_api.dart';

AuthSession account(String role) => AuthSession(token: 'test', expiresAt: null,
    username: 'test', role: role, actor: AuthActor.parse(role), permissions: const ['*']);

void main() {
  late MemorySessionStore store;
  late Dio dio;
  late List<RequestOptions> sent;
  late Json response;

  setUp(() {
    store = MemorySessionStore();
    dio = ApiClientFactory(sessionStore: store).dio;
    sent = [];
    response = {};
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      sent.add(options);
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: response));
    }));
  });

  test('Guru login is clean; forced password survives persistence and blocks staff, refresh and KBM', () async {
    await store.write(account('admin'));
    response = {'user': {'role': 'guru', 'must_change_password': true}, 'token': 'next'};
    final auth = AuthRepository(dio: dio, sessionStore: store);
    final result = await auth.login(username: '08123456789', password: 'test');
    expect(sent.single.data['username'], '08123456789');
    expect(sent.single.headers.containsKey('Authorization'), isFalse);
    expect(AuthSession.fromJson(result.data!.toJson())!.mustChangePassword, isTrue);
    for (final path in ['/dashboard', '/device-tokens', '/kbm/sessions', '/refresh']) {
      await expectLater(dio.post<dynamic>(path), throwsA(isA<DioException>()));
    }
    expect(sent, hasLength(1));
    expect((await auth.changePassword(currentPassword: 'test', newPassword: 'changed123')).ok, isTrue);
    expect(sent.last.data['new_password_confirmation'], 'changed123');
  });

  test('Guru always lands in KBM, parents and unrelated staff cannot navigate there', () {
    NavigationPolicy policy(String role) => NavigationPolicy(AuthState(status: AuthStatus.authenticated, session: account(role)));
    for (final path in ['/', '/login', '/chat', '/profil', '/scan-qr', '/notifications']) {
      expect(policy('guru').redirectAuthenticated(path), '/kbm');
    }
    for (final role in ['ortu', 'pkg_manager', 'other']) {
      expect(policy(role).redirectAuthenticated('/kbm'), policy(role).home);
    }
  });

  for (final role in journalFields.keys) {
    test('$role only writes own fields, never early or after account switch', () async {
      final user = account(role);
      await store.write(user);
      final api = KbmApi(dio, store, user);
      final row = {'id': 'lesson', 'can_submit': false};
      final fields = {'notes': 'a', 'realization_status': 'sebagian', 'reflection': 'b',
        'evaluation': 'c', 'observation': 'd', 'owner': 'x'};
      await expectLater(api.save(row, fields), throwsA(isA<KbmError>()));
      expect(sent, isEmpty);
      row['can_submit'] = true;
      response = {'data': <String, dynamic>{}};
      await api.save(row, fields);
      expect(sent.single.method, 'PUT');
      expect(sent.single.path, '/kbm/sessions/lesson/journal');
      expect((sent.single.data as Map).keys, unorderedEquals(role == 'guru'
          ? ['notes', 'realization_status'] : journalFields[role]!.keys));
      await store.write(account('ortu'));
      await expectLater(api.save(row, fields), throwsA(isA<KbmError>()));
      expect(sent, hasLength(1));
    });
  }

  test('semester plan keeps ordered IDs, UUID reopen, gaps and double publication guards', () async {
    final user = account('admin');
    await store.write(user);
    final api = KbmApi(dio, store, user);
    const id = '12345678-1234-1234-1234-123456789012';
    final draft = <String, dynamic>{'id': id, 'status': 'draft', 'publishable': true,
      'sessions': <Json>[{'teacher': 'Nama'}], 'gaps': ['guru']};
    response = {'data': draft};
    await api.generate({'semester': 2, 'start_time': '19:30', 'excluded_dates': ['2027-01-01'],
      'materials': {'smp_7': ['b', 'a']}});
    expect(sent.single.data['materials']['smp_7'], ['b', 'a']);
    await api.reopen(id);
    expect(sent.last.path, '/kbm/drafts/$id');
    await expectLater(api.publish(draft, confirmed: true), throwsA(isA<KbmError>()));
    draft['gaps'] = [];
    await expectLater(api.publish(draft, confirmed: false), throwsA(isA<KbmError>()));
    response = {'data': {'id': id, 'status': 'published'}};
    await api.publish(draft, confirmed: true);
    await expectLater(api.publish(draft, confirmed: true), throwsA(isA<KbmError>()));
    expect(sent, hasLength(3));
    expect(sent.last.data, {'confirm': true});
  });
}
