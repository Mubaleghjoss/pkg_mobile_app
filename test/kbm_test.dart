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

  test('reports fail closed across roles, children and session changes', () async {
    final parent = account('ortu');
    await store.write(parent);
    final api = KbmApi(dio, store, parent);
    final day = DateTime(2027, 1, 4);
    await expectLater(api.sessions('2027-01'), throwsA(isA<KbmError>()));
    await expectLater(api.schedule('2027-01'), throwsA(isA<KbmError>()));
    await expectLater(api.report('id'), throwsA(isA<KbmError>()));
    await expectLater(api.reports('week', day, student: 'a' * 64), throwsA(isA<KbmError>()));
    expect(sent, isEmpty);
    response = {'role':'admin', 'data':{'students':[]}};
    await expectLater(api.reports('week', day), throwsA(isA<KbmError>()));
    response = {'role':'ortu','data':{'students':[<String,dynamic>{},<String,dynamic>{}]}};
    await expectLater(api.reports('week', day), throwsA(isA<KbmError>()));
    await store.write(account('guru'));
    await expectLater(api.reports('week', day), throwsA(isA<KbmError>()));
    await expectLater(dio.post<dynamic>('/kbm/reports'), throwsA(isA<DioException>()));
    await expectLater(dio.get<dynamic>('/kbm/reports/other'), throwsA(isA<DioException>()));
    expect(sent, hasLength(2));
  });

  test('semester context is scoped, optional and limited to integer fields', () async {
    final user = account('siswa');
    await store.write(user);
    final api = KbmApi(dio, store, user);
    final day = DateTime(2027, 1, 4);
    final key = 'a' * 64;
    final data = <String,dynamic>{'students':[<String,dynamic>{'student':key}],
      'verified_context': <String,dynamic>{'quran_days':-1, 'task_days':'private',
        'linked_characters':null, 'net_task_points':0, 'secret':'private'}};
    response = {'role':'siswa','data':data};
    Future<Json> selected() => api.reports('semester', day, student:key);
    await expectLater(selected(), throwsA(isA<KbmError>()));
    expect((await api.reports('semester', day)).containsKey('verified_context'), isFalse);
    await expectLater(api.reports('semester', day, student:'b' * 64), throwsA(isA<KbmError>()));
    await expectLater(api.reports('semester', DateTime(2027,7), student:key), throwsA(isA<KbmError>()));
    expect(sent, hasLength(1));
    expect((await selected())['verified_context'], {'quran_days':null,'task_days':null,
      'linked_characters':null,'net_task_points':0});
    data.remove('verified_context');
    expect((await selected()).containsKey('verified_context'), isFalse);
    data['verified_context'] = null;
    expect((await selected()).containsKey('verified_context'), isFalse);
    data['students'] = [<String,dynamic>{'student':'b' * 64}];
    await expectLater(selected(), throwsA(isA<KbmError>()));
  });

  test('Guru allowlist matches method and whole route; no progress or admin calls', () async {
    final user = account('guru');
    await store.write(user);
    for (final path in ['/kbm/sessionsXYZ', '/kbm/catalog', '/kbm/sessions/id/progress', '/dashboard']) {
      await expectLater(dio.get<dynamic>(path), throwsA(isA<DioException>()));
    }
    await expectLater(dio.put<dynamic>('/kbm/schedule'), throwsA(isA<DioException>()));
    expect(sent, isEmpty);
    final api = KbmApi(dio, store, user);
    await expectLater(api.assess('id', 's', 'k', 4, verified: false), throwsA(isA<KbmError>()));
    await expectLater(api.assess('id', 's', 'k', 0, verified: true), throwsA(isA<KbmError>()));
    await api.assess('id', 's', 'k', null, verified: true);
    expect(sent.single.data, {'action': 'assessment', 'student': 's', 'target': 'k', 'rating': null, 'verified': true});
    await api.attend('id', 's', 'izin');
    expect(sent.last.data, {'action': 'presence', 'student': 's', 'status': 'izin'});
    await api.deliver('id', 'smp_7', 'other', 0, '', 'Ulang');
    expect(sent.last.data, {'action': 'delivery', 'grade': 'smp_7', 'pos': 'other', 'percent': 0, 'notes': '', 'handover': 'Ulang'});
    expect(sent.every((o) => o.method == 'PUT' && o.path == '/kbm/sessions/id/room'), isTrue);
  });

  for (final role in journalFields.keys) {
    test('$role schedule and role-specific room path', () async {
      final user = account(role);
      await store.write(user);
      final api = KbmApi(dio, store, user);
      response = {'role': role, 'data': []};
      await api.schedule('2027-03');
      expect(sent.single.path, '/kbm/schedule');
      expect(sent.single.queryParameters, {'month': '2027-03'});
      response = {'data': <String,dynamic>{}};
      await api.report('id');
      expect(sent.last.path, '/kbm/sessions/id/${role == 'guru' ? 'room' : 'progress'}');
      if (role != 'guru') await expectLater(api.attend('id', 's', 'izin'), throwsA(isA<KbmError>()));
      await store.write(account('ortu'));
      await expectLater(api.report('id'), throwsA(isA<KbmError>()));
      expect(sent, hasLength(2));
    });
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

  const lesson = '12345678-1234-1234-1234-123456789012';
  const other = '22345678-1234-1234-1234-123456789012';
  final day = DateTime(2027, 1, 4);
  final student = 'a' * 64, target = 'b' * 64, assessment = 'c' * 64;
  final summary = <String,dynamic>{'from':'2027-01-01','to':'2027-06-30',
    'student':<String,dynamic>{'student':student,'name':'Ayu','grade':'smp_7'},
    'details':[<String,dynamic>{'title':'Mad'}]};
  final draftCard = <String,dynamic>{'id':lesson,'status':'draft','summary':summary};

  for (final role in ['siswa','ortu','teacher','guru']) {
    test('$role cannot access drafts, wrong student or admin actions', () async {
      final user = account(role);
      await store.write(user);
      final api = KbmApi(dio,store,user);
      await expectLater(api.rapor(day, student), throwsA(isA<KbmError>()));
      await expectLater(api.replaceMain(lesson,target,assessment,'Sakit'), throwsA(isA<KbmError>()));
      if (role != 'guru') {
        await expectLater(api.duty(lesson), throwsA(isA<KbmError>()));
        await expectLater(api.evidence(lesson,student,target,assessment:assessment), throwsA(isA<KbmError>()));
      }
      expect(sent,isEmpty);
      final data = <String,dynamic>{...summary, 'students':[summary['student']], 'rapor':draftCard};
      response = {'role':role,'data':data};
      expect((await api.reports('semester',day))['rapor'],isNull);
      data['rapor'] = {...draftCard,'status':'verified'};
      expect((await api.reports('semester',day))['rapor'] != null, role == 'siswa' || role == 'ortu');
      data['students'] = [<String,dynamic>{'student':target}];
      expect((await api.reports('semester',day))['rapor'],isNull);
    });
  }

  test('Guru duty allowlist, rubric and scoped followups', () async {
    final user = account('guru');
    await store.write(user);
    final api = KbmApi(dio,store,user);
    final path = '/kbm/sessions/$lesson/duty';
    await expectLater(dio.put<dynamic>(path,data:{'action':'cover'}),throwsA(isA<DioException>()));
    await expectLater(dio.get<dynamic>('$path/extra'),throwsA(isA<DioException>()));
    await expectLater(dio.post<dynamic>(path),throwsA(isA<DioException>()));
    expect(sent,isEmpty);
    response = {'data':{'records':[]}};
    await api.duty(lesson);
    for (final finish in [false,true]) {
      response = {'data':{'records':[{'in':'19:35','out':finish ? '20:00' : null}]}};
      await api.punch(lesson,finish:finish);
      expect(sent.last.data,{'action':finish ? 'out' : 'in'});
    }
    expect(() => rubricScore({'accuracy':5}),throwsA(isA<KbmError>()));
    await api.evidence(lesson,student,target,rubric:{'accuracy':4,'fluency':3,'independence':4});
    expect(sent.last.data['rating'],4);
    await api.evidence(lesson,student,target,assessment:assessment);
    expect(sent.last.data['action'],'remedial');
    await api.evidence(lesson,student,target,assessment:assessment,task:other);
    expect(sent.last.data,{'action':'complete','student':student,'target':target,'assessment':assessment,'task':other});
  });

  test('Admin requires reviewed draft, checked capacity and expected mains', () async {
    final user = account('admin');
    await store.write(user);
    final api = KbmApi(dio,store,user);
    await expectLater(api.rapor(day,student,draftId:lesson),throwsA(isA<KbmError>()));
    await expectLater(api.generate({'capacity':1001}),throwsA(isA<KbmError>()));
    await expectLater(api.punch(lesson,finish:false),throwsA(isA<KbmError>()));
    expect(sent,isEmpty);
    response = {'data':draftCard};
    await api.rapor(day,student);
    expect(sent.single.data['action'],'draft');
    response = {'data':{...draftCard,'status':'verified'}};
    await api.rapor(day,student,draftId:lesson,reviewed:true);
    expect(sent.last.data,{'student':student,'date':'2027-01-04','action':'verify','id':lesson});
    for (final swap in [false,true]) {
      final action = swap ? 'swap' : 'cover';
      response = {'data':{'action':action}};
      await api.replaceMain(lesson,target,assessment,' Sakit ', swapWith:swap ? other : null);
      expect(sent.last.data,{'main':target,'teacher':assessment,'action':action,'reason':'Sakit',if(swap)'swap_with':other});
    }
    await expectLater(api.generate({'capacity':20}),throwsA(isA<KbmError>()));
  });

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
