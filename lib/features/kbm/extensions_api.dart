part of 'kbm_api.dart';

extension KbmExtensions on KbmApi {
  Json _scopeCard(Json card, DateTime day, String student) {
    Json basic(Json value) => {
      for (final key in ['id', 'summary', 'status', 'version'])
        if (value.containsKey(key)) key: value[key],
    };
    final visible = basic(card);
    if (card['status'] != 'verified' || card['version'] is! int || card['version'] < 1) return visible;
    void allow(String id) => _publications.add((student, day.month, id));
    allow(card['id']);
    if (owner.kbmRole != 'admin' || card['history'] is! List) return visible;
    final history = rows(card['history']);
    final correction = card['correction'];
    final seen = <String>{};
    for (final (index, item) in history.indexed) {
      _require(_uuid(item['id']) && seen.add(item['id']) && item['version'] == index + 1 &&
          const {'verified','draft','superseded'}.contains(item['status']) &&
          (item['reason'] == null || item['reason'] is String));
    }
    final published = history.where((h) => h['status'] == 'verified');
    final pending = history.where((h) => h['status'] == 'draft');
    _require(published.isNotEmpty && published.last['id'] == card['id'] && published.last['version'] == card['version']);
    if (correction != null) {
      _require(_validCard(correction, day, student, true) && correction['status'] == 'draft' &&
          pending.length == 1 && pending.single == history.last && history.last['id'] == correction['id'] &&
          history.last['version'] == correction['version']);
      visible['correction'] = basic(correction);
    } else {
      _require(pending.isEmpty);
    }
    for (final item in published) { allow(item['id']); }
    visible['history'] = history;
    return visible;
  }

  Future<void> correct(DateTime day, String student, String id, String reason) async {
    _require(owner.kbmRole == 'admin' && day.year == 2027 && _opaque(student) && _uuid(id) &&
        reason.trim().isNotEmpty && reason.trim().runes.length <= 500);
    final result = await _call('rapor', method:'POST', body:{
      'student':student, 'date':day.toIso8601String().substring(0,10),
      'action':'correct', 'id':id, 'reason':reason.trim(),
    });
    _require(_validCard(result, day, student, true) && result['status'] == 'draft' && result['id'] != id);
  }

  Future<Uint8List> officialPdf(DateTime day, String student, String version) async {
    final grant = (student, day.month, version);
    _require(canViewContext && day.year == 2027 && _publications.contains(grant));
    final snapshot = await store.readSnapshot();
    if (snapshot == null || !identical(snapshot.session, owner) || owner.isExpired) {
      throw const KbmError('Sesi telah berubah.');
    }
    final response = await dio.get<ResponseBody>('/kbm/reports', queryParameters:{
      'period':'semester', 'date':day.toIso8601String().substring(0,10),
      'student':student, 'format':'rapor', 'version':version,
    }, options: ApiClientFactory.requireSession(snapshot)
      ..followRedirects = false
      ..responseType = ResponseType.stream);
    final body = response.data;
    final mime = response.headers.value('content-type')?.split(';').first.trim().toLowerCase();
    if (body == null || response.statusCode != 200 || mime != 'application/pdf') {
      await body?.stream.listen(null).cancel();
      throw KbmError('PDF rapor tidak tersedia. Muat ulang laporan.', response.statusCode);
    }
    final buffer = BytesBuilder(copy:false);
    await for (final chunk in body.stream) {
      _require(buffer.length + chunk.length <= 20 * 1024 * 1024);
      buffer.add(chunk);
    }
    final bytes = buffer.takeBytes();
    _require(bytes.length > 5 && String.fromCharCodes(bytes,0,5) == '%PDF-' &&
        snapshot.isSameSession(await store.readSnapshot()) && !owner.isExpired && _publications.contains(grant));
    return bytes;
  }

  Future<List<Json>> reminders({String window = 'due', String state = 'all', String? student}) async {
    _require((parent || owner.kbmRole != null) &&
        const {'due','late','today','upcoming','all'}.contains(window) &&
        const {'all','pending','contacted'}.contains(state) && (student == null || _opaque(student)));
    _actions.clear();
    final filtered = window != 'due' || state != 'all' || student != null;
    final feed = rows(await _call('reminders', query: filtered ? {
      'window':window, 'state':state, 'student':?student,
    } : null));
    if (parent || owner.kbmRole == 'siswa') {
      _require(feed.map((r) => r['student']).toSet().length <= 1);
    }
    final result = <Json>[];
    for (final r in feed) {
      _require(_opaque(r['student']) && _opaque(r['target']) && r['title'] is String &&
          r['name'] is String && grades.contains(r['grade']) && r['overdue'] is bool &&
          r['contacted'] is bool && r['due'] is String &&
          (r['task'] == null || _uuid(r['task']) && _uuid(r['lesson']) && _opaque(r['assessment']) && r['date'] is String));
      final timing = r['timing'] ?? (r['overdue'] ? 'late' : 'today');
      _require((student == null || r['student'] == student) &&
          (!filtered || r['timing'] != null) && const {'late','today','upcoming'}.contains(timing) &&
          (window == 'all' || window == timing || window == 'due' && timing != 'upcoming') &&
          (state == 'all' || r['task'] != null && r['contacted'] == (state == 'contacted')));
      final enabled = timing != 'upcoming' && r['task'] != null && followUpLabels.containsKey(r['kind']) &&
          (owner.kbmRole == 'teacher' && r['action'] == 'contact' && r['contacted'] == false ||
           owner.kbmRole == 'guru' && r['action'] == 'complete');
      result.add(Map<String,dynamic>.unmodifiable({...r, 'timing':timing,
        'scheduled':r['scheduled'] == true && r['task'] != null && timing != 'upcoming' &&
            !(owner.kbmRole == 'teacher' && r['contacted']),
        if (!enabled) 'action':null}));
    }
    _actions.addAll(result.where((r) => r['action'] != null));
    return result;
  }

  Future<void> handleReminder(Json row) async {
    _require(_actions.remove(row));
    final body = {for (final field in ['student','target','assessment','task']) field:row[field]};
    if (row['action'] == 'contact') {
      _require(owner.kbmRole == 'teacher');
      final result = await _call('sessions/${row['lesson']}/contact', method:'PUT', body:body);
      _require(result is Json && result['contacted'] == true);
    } else {
      _require(owner.kbmRole == 'guru' && row['action'] == 'complete');
      await _record(row['lesson'], {...body,'action':'complete'});
    }
  }
}
