import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/display_text.dart';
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
      if (options.queryParameters['format'] == 'rapor') {
        handler.resolve(Response<ResponseBody>(requestOptions:options, statusCode:200,
          headers: Headers.fromMap({'content-type':['application/pdf']}),
          data: ResponseBody.fromString(response['pdf'] ?? '%PDF-1.4',200)));
        return;
      }
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: response));
    }));
  });

  test('attendance isolates roles, exact mutations and old sessions', () async {
    const id = '12345678-1234-1234-1234-123456789012';
    const start = '2027-01-04 19:30:00', end = '2027-01-04 20:30:00';
    final row = <String,dynamic>{'lesson':id,'teacher':'a'*64,'version':'b'*64,
      'start':start,'end':end,'in':start,'original_in':start,'history':[]};
    final event = <String,dynamic>{'id':id,'status':'pending'};
    for (final role in ['teacher','siswa','ortu']) {
      final user = account(role);
      await store.write(user);
      await expectLater(KbmApi(dio,store,user).attendance(), throwsA(isA<KbmError>()));
    }
    expect(sent,isEmpty);
    final guru = account('guru');
    await store.write(guru);
    final api = KbmApi(dio,store,guru);
    response = {'data':{'page':2,'more':false,'records':[row]}};
    await api.attendance(page:2);
    expect(sent.single.queryParameters, {'page':2});
    await expectLater(api.reviewAttendance(event, approve:true,note:'uji'),throwsA(isA<KbmError>()));
    await expectLater(api.submitAttendance(row,start:end,end:start,reason:'uji'),throwsA(isA<KbmError>()));
    response = {'data':{'status':'closed','out':end}};
    await api.submitAttendance(row);
    expect(sent.last.data,{'action':'out','version':'b'*64});
    response = {'data':event};
    await api.submitAttendance(row,start:start,end:end,reason:' uji ');
    expect(sent.last.data,{'action':'correct','version':'b'*64,'in':start,'out':end,'reason':'uji'});
    final admin = account('admin');
    await store.write(admin);
    await expectLater(api.attendance(),throwsA(isA<KbmError>()));
    final review = KbmApi(dio,store,admin);
    await expectLater(review.submitAttendance(row),throwsA(isA<KbmError>()));
    response = {'data':{'id':id,'status':'rejected'}};
    await review.reviewAttendance(event,approve:false,note:' tinjau ');
    expect(sent.last.path,'/kbm/attendance/corrections/$id');
    expect(sent.last.data,{'action':'reject','note':'tinjau'});
    expect(sent, hasLength(4));
  });

  test('Pamong filtered queue keeps upcoming tasks read-only and strips private context', () async {
    final user = account('teacher');
    await store.write(user);
    final api = KbmApi(dio,store,user);
    const id = '12345678-1234-1234-1234-123456789012';
    response = {'role':'teacher','data':[<String,dynamic>{'student':'a'*64,'name':'Uji','grade':'smp_7',
      'target':'b'*64,'assessment':'c'*64,'task':id,'lesson':id,'date':'2027-01-04','due':'2027-01-05',
      'overdue':false,'contacted':false,'timing':'upcoming','title':'Uji','action':'contact','kind':'hafalan_30'}]};
    final feed = await api.reminders(student:'a'*64,window:'upcoming',state:'pending');
    expect(sent.single.queryParameters,{'student':'a'*64,'window':'upcoming','state':'pending'});
    expect(feed.single['scheduled'],false);
    await expectLater(api.handleReminder(feed.single),throwsA(isA<KbmError>()));
    response = {'role':'teacher','data':{'students':[<String,dynamic>{'student':'a'*64}],
      'coaching':[for (final s in ['task','quran_days']) <String,dynamic>{'source':s,'title':'Uji','reason':'A','action':'B'}]}};
    expect((await api.reports('semester',DateTime(2027)))['coaching'],isNull);
    expect((await api.reports('semester',DateTime(2027),student:'a'*64))['coaching'],hasLength(1));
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

  test('legacy copy and interval codes normalize without changing payloads', () {
    for (final old in ['Murojaah','Muraja’ah','MUROJA`AH','Muroja\'ah','Murajaah hafalan','Deres hafalan hafalan']) {
      expect(displayText('A: $old!'), 'A: Deres hafalan!');
    }
    for (final days in [7,30,90]) {
      expect(displayText('hafalan_$days'), 'Deres hafalan ($days hari)');
      expect(displayText('Hafalan $days hari'), 'Deres hafalan ($days hari)');
      expect(displayText('Murojaah Deres hafalan ($days hari)'), 'Deres hafalan ($days hari)');
    }
  });

  for (final role in ['admin','ortu','siswa']) {
    test('$role only scoped verified UUIDs can fetch authenticated PDF', () async {
      final user = account(role);
      await store.write(user);
      final api = KbmApi(dio,store,user);
      final card = {...draftCard,'status':'verified','version':1,
        'correction':{...draftCard,'id':other,'version':2},
        'history':[{'id':lesson,'version':1,'status':'verified'},
          {'id':other,'version':2,'status':'draft','reason':'private'}]};
      response = {'role':role,'data':{...summary,'students':[summary['student']],'rapor':card}};
      final scoped = (await api.reports('semester', day))['rapor'] as Json;
      expect(scoped.containsKey('correction'),role == 'admin');
      expect(scoped.containsKey('history'),role == 'admin');
      await expectLater(api.officialPdf(day,student,other),throwsA(isA<KbmError>()));
      await expectLater(api.officialPdf(day,target,lesson),throwsA(isA<KbmError>()));
      expect(sent,hasLength(1));
      expect(await api.officialPdf(day,student,lesson), '%PDF-1.4'.codeUnits);
      expect(sent.last.queryParameters['version'], lesson);
      expect(sent.last.followRedirects,isFalse);
      expect(sent.last.headers['Authorization'],'Bearer test');
      response = {'pdf':'<html>not PDF'};
      await expectLater(api.officialPdf(day,student,lesson),throwsA(isA<KbmError>()));
      await expectLater(api.correct(day,student,other,' '),throwsA(isA<KbmError>()));
      if (role == 'admin') {
        response = {'data':draftCard};
        await api.correct(day,student,other,' Alasan ');
        expect(sent.last.data,{'action':'correct','student':student,'id':other,'date':'2027-01-04','reason':'Alasan'});
      } else {
        await expectLater(api.correct(day,student,other,'Alasan'),throwsA(isA<KbmError>()));
      }
    });
  }

  test('Room inventory, effective capacity, opaque locks and reference revisions', () async {
    final owner = account('admin');
    await store.write(owner);
    final api = KbmApi(dio, store, owner);
    const id = '12345678-1234-1234-1234-123456789012';
    const next = '22345678-1234-1234-1234-123456789012';
    const room = {'name':'Aula Barat','capacity':25};
    final target = <String,dynamic>{'key':'a'*64,'rubric_guide':{'domain':'tajwid',
      'criteria':{'fluency':'Lancarkan','accuracy':'Murojaah hafalan'}}};
    final lesson = <String,dynamic>{'slot':'opaque','editable':true,'teacher':'Guru','headcount':20,
      'room':{...room,'capacity':20},'targets':[target]};
    final draft = <String,dynamic>{'id':id,'status':'draft','publishable':true,'gaps':[],
      'capacity':20,'rooms':[room],'sessions':[lesson]};
    expect(criteriaFor(target).values,['Deres hafalan','Lancarkan','Kemandirian']);
    expect(criteriaFor({}),rubricLabels);
    for (final invalid in [[room,{...room,'name':' aula   BARAT '}],[{...room,'capacity':1001}],
        [{...room,'capacity':0}],[{...room,'name':' '}],List.generate(61,(i)=>{...room,'name':'$i'})]) {
      await expectLater(api.generate({'rooms':invalid}),throwsA(isA<KbmError>()));
    }
    expect(sent,isEmpty);
    response = {'data':draft};
    await api.generate({'rooms':[room],'capacity':20});
    expect(KbmApi.complete(draft),isTrue);
    expect(KbmApi.complete({...draft,'sessions':[{...lesson,'headcount':21}]}),isFalse);
    expect(KbmApi.complete({...draft,'sessions':[{...lesson,'room':null}]}),isFalse);
    Future<Json> revise(Json patch) => api.generate({'from_draft':id,...patch},previous:draft);
    await expectLater(revise({'room':{'slot':'opaque','name':'Other'}}),throwsA(isA<KbmError>()));
    await expectLater(revise({'room':{'slot':'wrong','name':null}}),throwsA(isA<KbmError>()));
    for (final name in ['Aula Barat',null]) {
      response = {'data':{...draft,'id':next,'room_locks':{'opaque':?name}}};
      final patch = {'room':{'slot':'opaque','name':name}};
      await revise(patch);
      expect(sent.last.data,{'from_draft':id,...patch});
    }
    const value = {'source':'Edisi uji','context':'Surat uji','type':'ayat','from':1,'to':286};
    Future<Json> reference(Json? v) => revise({'reference':{'target':target['key'],'value':v}});
    for (final bad in [{'from':0},{'to':287},{'type':'hadits'},{'source':' '},{'from':5,'to':4}]) {
      await expectLater(reference({...value,...bad}),throwsA(isA<KbmError>()));
    }
    expect(sent,hasLength(3));
    await expectLater(reference(value),throwsA(isA<KbmError>())); // ignored by older server
    response = {'data':{...draft,'id':next,'sessions':[{...lesson,'targets':[
      {...target,'reference':{...value,'status':'manual'}}]}]}};
    await reference(value);
    expect(sent.last.data['reference']['value'],value);
    response = {'data':{...draft,'id':next}};
    await reference(null);
    expect(sent.last.data['reference'],{'target':target['key'],'value':null});
  });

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
