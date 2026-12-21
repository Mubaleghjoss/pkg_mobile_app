import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  late List<RequestOptions> sent, reminders;
  bool offline = false;
  double scale = 1;
  setUp(() { offline = false; scale = 1; });
  Future<void> mount(WidgetTester tester, String role, {bool locked = false, bool preplan = false, bool linked = false, bool short = false, bool phase = false, bool crowded = false}) async {
    const target = {'grade': 'smp_7', 'pos': 'quran', 'key': 'k', 'title': 'Mad'};
    final row = <String, dynamic>{...lesson, if (preplan) 'can_submit': false,
      if (preplan) 'room':{'name':'Barat','capacity':24},
      if (short) ...{'rombel':'k7-8', 'grades':['smp_7'], 'end_time':'20:00', 'targets':[target],
        'positions':[{'pos':'quran','minutes':30,'review_grades':[]}]},
      if (linked) ...{'targets': [target], 'positions': [for (final p in ['quran','hadits','other'])
        {'pos': p, 'minutes': 30, 'review_grades': p == 'quran' ? [] : ['smp_7']} ]}};
    final user = AuthSession(token: 'test', expiresAt: null, username: 'user', role: role,
        actor: AuthActor.parse(role), permissions: const [], mustChangePassword: locked);
    final store = MemorySessionStore();
    await store.write(user);
    sent = [];
    reminders = [];
    final dio = ApiClientFactory(sessionStore: store).dio;
    bool entered = false;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      (o.path == '/kbm/reminders' ? reminders : sent).add(o);
      if (offline) {
        h.reject(DioException(requestOptions: o, type: DioExceptionType.receiveTimeout, message: 'private-error'));
        return;
      }
      const score = {'possible':2, 'assessed':1, 'coverage':0.5, 'mastery_mean':2, 'rotation':1,
        'remedial':1, 'murojaah':0, 'overdue':1};
      final single = role == 'ortu' || role == 'siswa' || o.queryParameters['student'] != null;
      if (o.path.endsWith('/duty') && o.method == 'PUT') entered = true;
      final semester = o.queryParameters['period'] == 'semester';
      final lateTerm = semester && DateTime.parse(o.queryParameters['date']).month > 6;
      final from = lateTerm ? '2027-07-01' : '2027-01-01';
      final to = lateTerm ? '2027-12-31' : semester ? '2027-06-30' : '2027-01-31';
      final data = switch (o.path) {
        '/kbm/attendance' => <String,dynamic>{'page':1,'more':false,'records':[<String,dynamic>{
          'lesson':id,'teacher':'a'*64,'version':'b'*64,'in':'2027-01-04 19:30:00','original_in':'2027-01-04 19:30:00',
          'start':'2027-01-04 19:30:00','end':'2027-01-04 21:00:00',
          'history':[if (role == 'admin') <String,dynamic>{'id':id,'status':'pending','reason':'Lupa keluar',
            'before_in':'2027-01-04 19:30:00','in':'2027-01-04 19:30:00','out':'2027-01-04 20:30:00','requested_at':'2027-01-05 09:00:00'}]}]},
        '/kbm/reminders' => [<String,dynamic>{if (phase) ...{'timing':'late','scheduled':true},'name':'Ana','grade':'smp_7','student':'a'*64,'target':'b'*64,
          'title':'MURAJA’AH hafalan surat','kind':'hafalan_30','due':'2028-01-02','overdue':true,
          'contacted':false,'lesson':id,'task':id,'date':'2027-12-03','assessment':'c'*64,
          'action':role == 'guru' ? 'complete' : 'contact'}],
        '/kbm/sessions/$id/contact' => {'contacted':true},
        '/kbm/sessions/$id/duty' => <String,dynamic>{'records':[if (entered) <String,dynamic>{'teacher':'d'*64,'in':'19:30','out':null}],
          if (role == 'admin') 'choices':[]},
        '/kbm/reports' => <String,dynamic>{'from':from,'to':to,'as_of':'2027-01-11','unmapped':0,
          if (phase && single) 'coaching':[<String,dynamic>{'source':'task','title':'Latihan uji','reason':'Uji','action':'Baca ulang'}],
          'verified_context': <String,dynamic>{'quran_days':0, 'task_days':null, 'linked_characters':2,
            'net_task_points':-5, 'private':'secret'},
          if (semester && single) 'rapor':<String,dynamic>{'id':id,'status':role == 'admin' ? 'draft' : 'verified',
            'summary':<String,dynamic>{'from':from,'to':to,
              'student':<String,dynamic>{...score,'student':'a'*64,'name':'Ayu','grade':'smp_7'},
              'details':[<String,dynamic>{'title':'Nilai tetap Murojaah Hafalan','pos':'quran','rating':4,'action':'murojaah','due':'2027-01-15',
                'reference':{'status':'manual','type':'ayat','from':2,'to':4,'source':'Edisi uji','context':'Contoh'},
                'rubric_guide':{'domain':'quran','criteria':{'fluency':'Baca lancar'}},
                'rubric':{'accuracy':4,'fluency':5,'independence':3},
                'tasks':[<String,dynamic>{'id':id,'kind':'hafalan_7','due':'2027-01-08','done':true}]}]}},
          'metrics':{...score,'planned_grade_minutes':30,'reported_grade_minutes':30,'delivered_grade_minutes':0},
          'students':[for (final name in ['Ayu', if (!single) 'Dwi'])
            <String,dynamic>{...score,'student':(name == 'Ayu' ? 'a' : 'b') * 64,'name':name,'grade':'smp_7'}],
          'details':[if (single) {'title':'Bacaan','pos':'quran','rating':2,'action':'remedial','due':'2027-01-08',
            'rated':'2027-01-01','first':'2027-01-01','last':'2027-01-01','overdue':true}]},
        '/kbm/sessions' || '/kbm/schedule' => [row],
        '/kbm/sessions/$id/room' || '/kbm/sessions/$id/progress' => <String,dynamic>{
          'can_write': true, 'targets': [target], 'students': [<String,dynamic>{'student': 's', 'name': 'Ayu',
            'grade': 'smp_7', 'ratings': [<String,dynamic>{'target': 'k', 'rating': 3}]}],
        },
        '/kbm/sessions/$id' => row,
        '/kbm/drafts/$id' || '/kbm/drafts' => {'id': o.method == 'GET' ? id : '22345678-1234-1234-1234-123456789012',
          'status': 'draft', 'publishable': true, 'semester': 2,
          'start_time': '19:30', 'excluded_dates': [], 'gaps': [if (crowded) ...[
            for (var day = 1; day <= 25; day++) '2027-01-${day.toString().padLeft(2, '0')} sma: guru',
            '2027-02-02 smp_7: kode_baru', 'tanpa_tanggal',
          ]],
          if (phase) 'coverage':<String,dynamic>{'meeting_days':1,'needs_review':true,'schedule_ready':true,
            'grades':[<String,dynamic>{'grade':'smp_7','positions':[<String,dynamic>{'pos':'quran','minutes':30,
              'meetings':1,'assigned_meetings':1,'parts':2,'targets':1,'requires_sharing':true,
              'issues':[<String,dynamic>{'code':'missing_reference','target':'k','title':'Mad'}]}]}]},
          'teachers':[{'name':'Calon','key':'a' * 64}],
          'sessions': [if (crowded) ...List.filled(156, lesson) else if (!short) lesson else <String,dynamic>{...row, 'editable':true,
            'slot':'2027-01-01@19:30@k7-8', 'targets':[<String,dynamic>{...target,'piece':'b' * 64}]}]},
        '/kbm/drafts/$id/publish' => {'status': 'published', 'id': id},
        _ => o.data,
      };
      h.resolve(Response(requestOptions: o, statusCode: 200, data: {'data': data, 'role':role}));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      authControllerProvider.overrideWith(() => _Auth(user)),
      sessionStoreProvider.overrideWithValue(store), dioProvider.overrideWithValue(dio),
    ], child: MaterialApp(theme: phase && role == 'admin' ? ThemeData.dark() : ThemeData.light(), builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: role == 'ortu' ? const ParentKbmReport() : const KbmScreen())));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final role in ['guru','admin','teacher','siswa']) {
    testWidgets('$role compact large text attendance gates and history', (tester) async {
      await tester.binding.setSurfaceSize(const Size(340,620));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      scale = 1.6;
      await mount(tester,role,phase:true);
      if (role == 'guru' || role == 'admin') {
        await tap(tester,find.text('Presensi guru'));
        expect(find.textContaining('Tugas terbuka'),findsOneWidget);
        await tap(tester,find.text(role == 'admin' ? 'Setujui' : 'Ajukan koreksi'));
        expect(find.text(role == 'admin' ? 'Catatan untuk guru' : 'Alasan'),findsOneWidget);
        expect(find.text(role == 'admin' ? 'Ajukan koreksi' : 'Setujui'),findsNothing);
      } else {
        expect(find.text('Presensi guru'),findsNothing);
      }
      expect(tester.takeException(),isNull);
    });
  }

  testWidgets('Pamong opens scheduled task semester with scoped coaching', (tester) async {
    await mount(tester,'teacher',phase:true);
    await tap(tester,find.textContaining('1 terlambat'));
    expect(find.textContaining('Terjadwal'),findsOneWidget);
    await tap(tester,find.text('Buka rekap semester'));
    expect(sent.last.queryParameters,{'period':'semester','date':'2027-12-03','student':'a'*64});
    expect(find.text('Latihan uji'),findsOneWidget);
    await tap(tester,find.text('Tutup rekap pengingat'));
    expect(find.text('Latihan uji'),findsNothing);
  });

  testWidgets('coverage opens exact target in original class', (tester) async {
    await mount(tester,'admin',short:true,phase:true);
    await tap(tester,find.text('Rencanakan semester'));
    await tester.scrollUntilVisible(find.byType(TextField),200);
    await tester.enterText(find.byType(TextField),id);
    await tap(tester,find.text('Buka kembali draf'));
    await tap(tester,find.text('Cakupan kurikulum'));
    await tap(tester,find.text('Kelas SMP 7'));
    await tap(tester,find.textContaining('Buka target • SMP 7'));
    expect(find.textContaining('Rujukan manual, belum diverifikasi'),findsOneWidget);
  });

  for (final role in ['teacher','guru','ortu']) {
    testWidgets('$role automatic reminders render legacy terms and enforce actions', (tester) async {
      await mount(tester, role);
      expect(reminders.single.queryParameters, isEmpty);
      await tap(tester, find.textContaining('1 terlambat'));
      expect(find.textContaining('Deres hafalan surat'), findsOneWidget);
      expect(find.textContaining('Deres hafalan (30 hari)'), findsOneWidget);
      expect(find.textContaining('hafalan hafalan'), findsNothing);
      if (role == 'ortu') {
        expect(find.text('Catat pendampingan Pamong'), findsNothing);
        return;
      }
      await tap(tester, find.text(role == 'guru' ? 'Tandai selesai' : 'Catat pendampingan Pamong'));
      await tap(tester, find.text('Ya, simpan'));
      final put = sent.singleWhere((o) => o.method == 'PUT');
      expect(put.path, '/kbm/sessions/$id/${role == 'guru' ? 'room' : 'contact'}');
      expect(put.data, {'student':'a'*64,'target':'b'*64,'assessment':'c'*64,'task':id,
        if (role == 'guru') 'action':'complete'});
      expect(reminders, hasLength(2));
    });
  }

  testWidgets('short mixed group uses visible grade and actual minutes', (tester) async {
    await mount(tester, 'siswa', short:true);
    await tap(tester, find.text('K7-8'));
    await tap(tester, find.textContaining('Pengajar'));
    expect(find.textContaining('90 menit'), findsNothing);
    expect(find.textContaining('SMP 8'), findsNothing);
    expect(find.textContaining('19:30–20:00 WIB'), findsNWidgets(2));
  });

  testWidgets('parent sees only scoped report and due suggestions', (tester) async {
    await mount(tester, 'ortu');
    expect(sent.single.path, '/kbm/reports');
    expect(sent.single.queryParameters.keys, unorderedEquals(['period','date']));
    expect(find.textContaining('Tersampaikan: 0'), findsOneWidget);
    expect(find.textContaining('Cakupan: 50%'), findsOneWidget);
    expect(find.textContaining('Penguasaan: 2/5'), findsOneWidget);
    expect(find.text('Semua jadwal'), findsNothing);
    await tester.scrollUntilVisible(find.textContaining('Remedial • 2027-01-08'), 150);
  });

  testWidgets('Guru drills down using student key and same period', (tester) async {
    await mount(tester, 'guru');
    await tap(tester, find.text('Laporan KBM'));
    await tap(tester, find.text('Tahun'));
    final query = sent.last.queryParameters;
    expect(query['period'], 'year');
    await tester.scrollUntilVisible(find.textContaining('Ayu'), 150);
    await tap(tester, find.textContaining('Ayu'));
    expect(sent.last.queryParameters, {...query,'student':'a' * 64});
    expect(find.textContaining('Dwi'), findsNothing);
    await tap(tester, find.text('Kembali ke daftar siswa'));
    expect(sent.last.queryParameters, query);
  });

  for (final role in ['siswa','ortu','admin','teacher','guru']) {
    testWidgets('$role semester context requires explicit eligible selection', (tester) async {
      await mount(tester, role);
      if (role != 'ortu') await tap(tester, find.text('Laporan KBM'));
      await tap(tester, find.text('Semester'));
      expect(find.text('Aktivitas terverifikasi'), findsNothing);
      final self = role == 'siswa' || role == 'ortu';
      final select = self ? find.text('Lihat aktivitas terverifikasi') : find.textContaining('Ayu');
      await tester.scrollUntilVisible(select, 150);
      await tap(tester, select);
      expect(sent.last.queryParameters['student'], 'a' * 64);
      if (!self && role != 'admin') {
        expect(find.text('Aktivitas terverifikasi'), findsNothing);
        return;
      }
      expect(find.text('Hari membaca Al-Qur’an: 0'), findsOneWidget);
      expect(find.text('Pasangan tugas PKG dan tanggal: —'), findsOneWidget);
      expect(find.text('Karakter aktif terkait: 2'), findsOneWidget);
      expect(find.text('Poin bersih tugas: -5'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
      expect(find.textContaining('a' * 64), findsNothing);
      await tap(tester, find.text('Bulan'));
      expect(sent.last.queryParameters.containsKey('student'), !self);
      expect(find.text('Aktivitas terverifikasi'), findsNothing);
    });
  }

  testWidgets('narrow phone, large text and timeout clear stale context until retry', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    scale = 2;
    await mount(tester, 'ortu');
    await tap(tester, find.text('Semester'));
    final select = find.text('Lihat aktivitas terverifikasi');
    await tester.scrollUntilVisible(select, 120);
    await tap(tester, select);
    final points = find.text('Poin bersih tugas: -5');
    await tester.scrollUntilVisible(points, 150);
    expect(tester.takeException(), isNull);
    final refresh = find.byTooltip('Muat ulang');
    await tester.scrollUntilVisible(refresh, -150);
    offline = true;
    await tap(tester, refresh);
    await tester.scrollUntilVisible(find.byIcon(Icons.info_outline), 120);
    expect(find.textContaining('Periksa koneksi'), findsOneWidget);
    expect(find.textContaining('private-error'), findsNothing);
    expect(find.text('Aktivitas terverifikasi'), findsNothing);
    offline = false;
    await tap(tester, refresh);
    await tester.scrollUntilVisible(points, 150);
    expect(tester.takeException(), isNull);
    expect(sent.every((o) => o.method == 'GET' && o.path == '/kbm/reports'), isTrue);
  });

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
      expect(sent.map((o) => o.path), contains('/kbm/sessions/$id/progress'));
      expect(sent.where((o) => o.path.endsWith('/duty')), hasLength(role == 'admin' ? 1 : 0));
      expect(sent.every((o) => o.method == 'GET'), isTrue);
    });
  }

  testWidgets('Guru punch refreshes state without showing keys', (tester) async {
    await mount(tester,'guru',linked:true);
    await tap(tester,find.textContaining('Pengajar'));
    await tap(tester,find.text('Masuk tugas'));
    expect(sent.where((o) => o.method == 'PUT').single.data, {'action':'in'});
    expect(sent.last.method,'GET');
    expect(find.text('Keluar tugas'),findsOneWidget);
    expect(find.textContaining('d'*64),findsNothing);
  });

  for (final role in ['siswa','ortu']) {
    testWidgets('$role sees verified snapshot separately from live data', (tester) async {
      await mount(tester,role);
      if (role == 'siswa') await tap(tester,find.text('Laporan KBM'));
      await tap(tester,find.text('Semester'));
      await tap(tester,find.text('Rapor terverifikasi'));
      expect(find.textContaining('Nilai tetap Deres hafalan •'),findsOneWidget);
      expect(find.textContaining('Tugas: Deres hafalan (7 hari)'),findsOneWidget);
      expect(find.textContaining('belum diverifikasi: Edisi uji, Contoh, ayat 2–4'),findsOneWidget);
      expect(find.text('Ketepatan 4 • Baca lancar 5 • Kemandirian 3'),findsOneWidget);
      expect(find.textContaining('Hasil terkini'),findsOneWidget);
      expect(find.textContaining(id),findsNothing);
      expect(find.textContaining('Konfirmasi'),findsNothing);
      expect(sent.last.queryParameters.containsKey('student'),isFalse);
    });
  }

  testWidgets('Admin must review before permanent verification; failed response reloads once', (tester) async {
    await mount(tester,'admin');
    await tap(tester,find.text('Laporan KBM'));
    await tap(tester,find.text('Semester'));
    await tester.scrollUntilVisible(find.textContaining('Ayu'),150);
    await tap(tester,find.textContaining('Ayu'));
    await tester.scrollUntilVisible(find.text('Tinjau draf rapor'), 100);
    await tap(tester,find.text('Tinjau draf rapor'));
    final confirm = find.widgetWithText(FilledButton,'Verifikasi dan terbitkan');
    expect(tester.widget<FilledButton>(confirm).onPressed,isNull);
    expect(find.textContaining('Permanen:'),findsOneWidget);
    await tap(tester,find.byType(Checkbox));
    await tap(tester,confirm);
    expect(sent.where((o) => o.method == 'POST').single.data['id'],id);
    expect(sent.last.path,'/kbm/reports');
    expect(find.textContaining('Status belum pasti'),findsOneWidget);
  });

  testWidgets('locked Guru sees only password and logout', (tester) async {
    await mount(tester, 'guru', locked: true);
    expect(find.text('Ganti password'), findsOneWidget);
    expect(find.byTooltip('Keluar'), findsOneWidget);
    expect(find.byTooltip('Perpanjang sesi'), findsNothing);
    expect(sent, isEmpty);
    expect(reminders, isEmpty);
  });

  testWidgets('published preplan keeps teacher visible without assuming practice or enabling submissions', (tester) async {
    await mount(tester, 'guru', preplan: true);
    await tap(tester, find.textContaining('Pengajar'));
    expect(find.textContaining('Guru: Pengajar'), findsOneWidget);
    expect(find.textContaining('Ruang Barat • maks. 24 siswa'), findsOneWidget);
    expect(find.text('Belum ada target materi untuk sesi ini.'), findsOneWidget);
    expect(find.text('Pengulangan / latihan'), findsNothing);
    expect(find.text('Simpan jurnal'), findsNothing);
    expect(sent.map((o) => o.method), ['GET', 'GET']);
  });

  testWidgets('admin enters a named room and normalizes spaces', (tester) async {
    await mount(tester,'admin');
    await tap(tester,find.text('Rencanakan semester'));
    await tester.scrollUntilVisible(find.textContaining('Daftar ruang'), 150);
    await tap(tester,find.textContaining('Daftar ruang'));
    await tap(tester,find.text('Tambah ruang'));
    await tester.enterText(find.byType(TextFormField).first,' Aula   Utama ');
    await tester.enterText(find.byType(TextFormField).last,'25');
    await tester.pumpAndSettle();
    await tap(tester,find.text('Tambah'));
    expect(find.text('Aula Utama • 25 siswa'),findsOneWidget);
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

  testWidgets('rombel validates partitions and retains the weekday and position', (tester) async {
    await mount(tester, 'admin');
    await tap(tester, find.text('Rencanakan semester'));
    await tester.scrollUntilVisible(find.textContaining('Rombel •'), 150);
    await tap(tester, find.textContaining('Rombel •'));
    await tap(tester, find.text('Selasa'));
    await tap(tester, find.text('Hadits'));
    final partition = find.widgetWithText(TextField, 'Susunan kelas');
    await tester.enterText(partition, '7+7,9,10+11,12');
    await tap(tester, find.text('Tambah aturan Selasa • Hadits'));
    expect(find.textContaining('masing-masing tepat sekali'), findsOneWidget);
    await tester.enterText(partition, '7+8,9,10+11,12');
    await tap(tester, find.text('Tambah aturan Selasa • Hadits'));
    expect(find.text('Selasa • Hadits\n7+8,9,10+11,12'), findsOneWidget);
  });

  for (final pin in [true, false]) {
    testWidgets('draft revision sends only source and ${pin ? 'pin' : 'move'}', (tester) async {
      await mount(tester, 'admin', short:true);
      await tap(tester, find.text('Rencanakan semester'));
      await tester.scrollUntilVisible(find.byType(TextField), 200);
      await tester.enterText(find.byType(TextField), id);
      await tap(tester, find.text('Buka kembali draf'));
      await tester.scrollUntilVisible(find.text('Atur guru & target'), 200, scrollable: find.byType(Scrollable).first);
      await tap(tester, find.text('Atur guru & target'));
      await tap(tester, find.byType(DropdownButton<String>).at(pin ? 0 : 1));
      await tap(tester, find.textContaining(pin ? 'Calon' : '• saat ini').last);
      expect(sent.last.data, {'from_draft':id,
        if (pin) 'pin':{'slot':'2027-01-01@19:30@k7-8','teacher':'a' * 64}
        else 'move':{'piece':'b' * 64,'date':'2027-01-01'}});
      expect(find.text('22345678-1234-1234-1234-123456789012'), findsOneWidget);
    });
  }

  for (final dark in [false, true]) {
    testWidgets('320px large draft groups gaps and blocks publishing, dark=$dark', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      scale = 1.6;
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      Future<void> reveal(Finder target) => tester.scrollUntilVisible(target, 180,
          scrollable: find.byType(Scrollable).first);
      await mount(tester, 'admin', phase: dark, crowded: true);
      await tap(tester, find.text('Rencanakan semester'));
      await reveal(find.text('Pilih jam mulai di atas untuk melanjutkan.'));
      await reveal(find.byType(TextField));
      await tester.enterText(find.byType(TextField), id);
      await tap(tester, find.text('Buka kembali draf'));
      expect(find.text('156 sesi'), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      await tap(tester, find.byTooltip('Salin UUID draf'));
      expect(copied, id);
      expect(find.text('UUID draf disalin.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await reveal(find.text('27 kendala jadwal'));
      final jan = find.text('Januari 2027 • 25');
      expect(find.text('SMA • Guru belum ditentukan'), findsNothing);
      await tap(tester, jan);
      expect(find.text('SMA • Guru belum ditentukan'), findsNWidgets(25));
      expect(find.text('Jumat, 22 Januari'), findsOneWidget);
      await tap(tester, jan);
      await tap(tester, find.text('Februari 2027 • 1'));
      expect(find.text('SMP 7 • kode_baru'), findsOneWidget);
      await tap(tester, find.text('Lainnya • 1'));
      expect(find.text('tanpa_tanggal'), findsOneWidget);
      await reveal(find.text('Penugasan & target'));
      final list = tester.widget<ListView>(find.byType(ListView));
      final children = (list.childrenDelegate as SliverChildListDelegate).children;
      expect(children.whereType<CheckboxListTile>(), isEmpty);
      expect(children.whereType<FilledButton>(), isEmpty);
      expect(sent.any((o) => o.path.endsWith('/publish')), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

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
