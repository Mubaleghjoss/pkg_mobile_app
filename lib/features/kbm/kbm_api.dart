import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/display_text.dart';

import '../../core/api_config.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/session_store.dart';

part 'operations_api.dart';
part 'attendance_api.dart';
part 'extensions_api.dart';
part 'academic_api.dart';

const operationsEnabled = ApiConfig.staging || ApiConfig.localQa;
typedef Json = Map<String, dynamic>;
const grades = ['smp_7', 'smp_8', 'smp_9', 'sma_10', 'sma_11', 'sma_12'];
const journalFields = {
  'admin': {'evaluation': 'Evaluasi'},
  'teacher': {'observation': 'Observasi'},
  'siswa': {'reflection': 'Refleksi'},
  'guru': {'notes': 'Catatan pelaksanaan', 'obstacles': 'Kendala (opsional)', 'follow_up': 'Tindak lanjut (opsional)'},
};
const realization = {
  'terlaksana': 'Terlaksana', 'sebagian': 'Sebagian', 'tidak_terlaksana': 'Tidak terlaksana',
};

class KbmError implements Exception {
  const KbmError(this.message, [this.status]);
  final String message;
  final int? status;
}

String kbmMessage(Object error) => error is KbmError ? error.message :
    'KBM 2027 belum tersedia. Periksa koneksi atau coba lagi nanti.';

List<Json> rows(dynamic value) => List<Json>.from(value as List);

class KbmApi {
  KbmApi(this.dio, this.store, this.owner);
  final Dio dio;
  final SessionStore store;
  final AuthSession owner;

  void Function()? onMutation;
  final _publications = <(String, int, String)>{};
  final _actions = <Json>{};
  bool get parent => owner.actor == AuthActor.ortu && owner.role == 'ortu';

  Future<dynamic> _call(String path, {String method = 'GET', Json? body, String? month, Json? query}) async {
    final reports = (path == 'reports' || operationsEnabled && path == 'reminders') && method == 'GET';
    final attendance = operationsEnabled && owner.isGuru &&
        (path == 'attendance' || path.startsWith('attendance/'));
    final snapshot = await store.readSnapshot();
    if (snapshot == null || !identical(snapshot.session, owner) || owner.isExpired ||
        (owner.kbmRole == null && !(parent && reports)) || (owner.isGuru && owner.mustChangePassword) ||
        (!reports && !attendance && path != 'schedule' && !path.startsWith('sessions') && owner.kbmRole != 'admin')) {
      throw const KbmError('Sesi tidak sesuai. Silakan masuk kembali.');
    }
    final response = await dio.request<dynamic>('/kbm/$path', data: body,
        queryParameters: month == null ? query : {'month': month},
        options: ApiClientFactory.requireSession(snapshot)..method = method).whenComplete(() {
      if (operationsEnabled && method != 'GET') onMutation?.call();
    });
    if (!snapshot.isSameSession(await store.readSnapshot())) {
      throw const KbmError('Sesi telah berubah.');
    }
    final result = ApiResponseMapper.map(response);
    if (!result.ok) {
      throw KbmError(switch (result.statusCode) {
        403 => 'Akses KBM belum tersedia untuk akun ini.',
        404 => 'KBM atau data yang dipilih belum tersedia.',
        409 => 'Data berubah atau belum memenuhi syarat. Muat ulang sesi atau buat draf baru dan periksa kembali.',
        422 => 'Periksa kembali isian, batas materi, dan waktu kegiatan.',
        429 => 'Terlalu banyak permintaan. Coba lagi dalam satu menit.',
        _ => 'Layanan KBM belum tersedia. Coba lagi nanti.',
      }, result.statusCode);
    }
    final role = result.data?['role'];
    if ((reports || role != null) && role != (parent ? 'ortu' : owner.kbmRole)) {
      throw const KbmError('Peran akun tidak sesuai.');
    }
    return result.data?['data'];
  }

  Future<List<Json>> sessions(String month) async => rows(await _call('sessions', month: month));
  Future<List<Json>> schedule(String month) async => rows(await _call('schedule', month: month));

  // Only reuse the opaque key from this session's unfiltered semester roster.
  String? _ownLearner;
  int? _ownTerm;
  bool get canViewContext => operationsEnabled && (parent || const {'admin','siswa'}.contains(owner.kbmRole));

  Future<Json> reports(String period, DateTime day, {String? student, String? grade}) async {
    final self = parent || owner.kbmRole == 'siswa';
    final term = day.month <= 6 ? 1 : 2;
    final semester = canViewContext && period == 'semester';
    if (day.year != 2027 || !const {'day','week','month','semester','year'}.contains(period) ||
        (student != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(student)) ||
        (grade != null && !grades.contains(grade)) ||
        (self && (grade != null || student != null && (!semester || student != _ownLearner || term != _ownTerm)))) {
      throw const KbmError('Periksa pilihan laporan.');
    }
    _publications.clear();
    if (self && student == null) _ownLearner = null;
    final data = await _call('reports', query: {
      'period': period, 'date': day.toIso8601String().substring(0, 10),
      'student': ?student, 'grade': ?grade,
    }) as Json;
    final roster = rows(data['students']);
    if ((self && roster.length > 1) ||
        (student != null && (roster.length != 1 || roster.single['student'] != student))) {
      throw const KbmError('Cakupan laporan tidak sesuai.');
    }
    final scoped = {...data}..remove('rapor')..remove('verified_context')..remove('coaching');
    if (operationsEnabled && student != null && data['coaching'] is List) {
      scoped['coaching'] = [for (final step in (data['coaching'] as List).whereType<Json>())
        if ((const {'task','closed','assessment'}.contains(step['source']) ||
            semester && const {'quran_days','task_days'}.contains(step['source']) &&
                data['verified_context'] is Json && data['verified_context'][step['source']] is int &&
                data['verified_context'][step['source']] > 0) &&
            ['title','reason','action'].every((k) => step[k] is String) &&
            (step['due'] == null || step['due'] is String))
          <String,dynamic>{for (final k in ['source','title','reason','action','due','target']) k:step[k]},
      ];
    }
    if (!semester || roster.length != 1) return scoped;
    if (self && student == null && _opaque(roster.single['student'])) {
      _ownLearner = roster.single['student'];
      _ownTerm = term;
    }
    final context = data['verified_context'];
    if (student != null && context is Json) {
      const fields = ['quran_days', 'task_days', 'linked_characters', 'net_task_points'];
      final values = <String, int?>{};
      for (final key in fields) {
        final value = context[key];
        values[key] = value is int && (key == 'net_task_points' || value >= 0) ? value : null;
      }
      scoped['verified_context'] = values;
    }
    if (data.containsKey('rapor')) {
      final card = data['rapor'];
      if (card == null || _validCard(card, day, roster.single['student'], owner.kbmRole == 'admin') &&
          card['summary']['from'] == data['from'] && card['summary']['to'] == data['to']) {
        scoped['rapor'] = card == null ? null : _scopeCard(card, day, roster.single['student']);
      }
    }
    return scoped;
  }

  Future<Json> report(String id) async => await _call(
      'sessions/${Uri.encodeComponent(id)}/${owner.isGuru ? 'room' : 'progress'}') as Json;

  Future<void> _record(String id, Json action) async {
    if (!owner.isGuru) throw const KbmError('Hanya untuk guru yang bertugas.');
    await _call('sessions/${Uri.encodeComponent(id)}/room', method: 'PUT', body: action);
  }

  Future<void> deliver(String id, String grade, String pos, int percent, String notes, String handover) =>
      _record(id, {'action': 'delivery', 'grade': grade, 'pos': pos, 'percent': percent,
        'notes': notes.trim(), 'handover': handover.trim()});

  Future<void> attend(String id, String student, String status) =>
      _record(id, {'action': 'presence', 'student': student, 'status': status});

  Future<void> assess(String id, String student, String target, int? rating, {required bool verified}) async {
    if (!verified || (rating != null && (rating < 1 || rating > 5))) {
      throw const KbmError('Konfirmasi nilai 1–5 atau penghapusan.');
    }
    await _record(id, {'action': 'assessment', 'student': student, 'target': target,
      'verified': true, 'rating': rating});
  }

  Future<Json> detail(String id) async => await _call('sessions/${Uri.encodeComponent(id)}') as Json;
  Future<Json> save(Json session, Json fields) async {
    if (owner.kbmRole == null || session['can_submit'] != true) throw const KbmError('Jurnal belum dibuka.');
    final body = <String, String>{};
    for (final key in journalFields[owner.kbmRole]!.keys) {
      final text = (fields[key] as String? ?? '').trim();
      if (text.runes.length > 2000 || (text.isEmpty && !{'obstacles', 'follow_up'}.contains(key))) {
        throw const KbmError('Lengkapi jurnal, maksimal 2.000 karakter per kolom.');
      }
      if (text.isNotEmpty) body[key] = text;
    }
    if (owner.isGuru) {
      final status = fields['realization_status'];
      if (!realization.containsKey(status)) throw const KbmError('Pilih status pelaksanaan.');
      body['realization_status'] = status as String;
    }
    final id = Uri.encodeComponent(session['id'] as String);
    return await _call('sessions/$id/journal', method: 'PUT', body: body) as Json;
  }

  Future<List<Json>> catalog() async => rows(await _call('catalog'));
  Future<Json> generate(Json plan, {Json? previous}) async {
    if (_academic(plan) && (owner.kbmRole != 'admin' || !_validPatch(plan,previous))) {
      throw const KbmError('Periksa ruang dan rujukan pada draf.');
    }
    final capacity = plan['capacity'];
    if (capacity != null && (!operationsEnabled || capacity is! int || capacity < 1 || capacity > 1000)) {
      throw const KbmError('Kapasitas harus 1–1.000 siswa.');
    }
    final result = await _call('drafts', method: 'POST', body: plan) as Json;
    if (!_echoed(plan, previous, result)) {
      throw const KbmError('Ruang atau rujukan belum sesuai. Periksa kembali draf.');
    }
    if (capacity != null && (result['capacity'] != capacity ||
        rows(result['sessions']).any((s) => s['headcount'] is! int))) {
      throw const KbmError('Kapasitas belum diperiksa server. Jangan terbitkan draf ini.');
    }
    return result;
  }
  bool get canListDrafts => operationsEnabled && owner.kbmRole == 'admin' && !owner.mustChangePassword;

  Future<({List<Json> records, bool more})> savedDrafts(int page) async {
    const unavailable = KbmError('Daftar draf belum tersedia. Gunakan UUID draf.');
    if (!canListDrafts || page < 1 || page > 1000000) throw unavailable;
    final data = await _call('drafts', query: {'page': page});
    if (data is! Json || data['page'] != page || data['more'] is! bool ||
        data['records'] is! List || data['records'].length > 10) {
      throw unavailable;
    }
    final records = <Json>[];
    for (final item in data['records']) {
      if (item is! Json || !_uuid(item['id']) || !const {1, 2}.contains(item['semester']) ||
          item['start_time'] is! String || !RegExp(r'^(?:1[89]|2[01]):[0-5]\d$|^22:[0-2]\d$').hasMatch(item['start_time']) ||
          item['created_at'] is! String || !RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$').hasMatch(item['created_at'])) {
        throw unavailable;
      }
      records.add({for (final key in ['id', 'semester', 'start_time', 'created_at']) key: item[key]});
    }
    return (records: records, more: data['more'] as bool);
  }

  Future<Json> reopen(String id) async {
    if (!RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$').hasMatch(id)) {
      throw const KbmError('Masukkan UUID draf yang lengkap.');
    }
    final data = await _call('drafts/$id') as Json;
    if (data['id'] is! String || data['id'].toLowerCase() != id.toLowerCase()) {
      throw const KbmError('UUID draf tidak sesuai.');
    }
    return data;
  }

  static bool complete(Json draft) => draft['status'] == 'draft' && draft['publishable'] == true &&
      (!_academic(draft) || operationsEnabled && _checkedRooms(draft, publishing:true)) &&
      (draft['gaps'] as List).isEmpty && (draft['sessions'] as List).isNotEmpty &&
      rows(draft['sessions']).every((s) => '${s['teacher'] ?? ''}'.trim().isNotEmpty);

  final _attempts = <String>{};
  Future<void> publish(Json draft, {required bool confirmed}) async {
    final id = draft['id'] as String;
    if (!confirmed || !complete(draft) || !_attempts.add(id)) {
      throw const KbmError('Periksa draf atau buka kembali status penerbitan.');
    }
    final data = await _call('drafts/${Uri.encodeComponent(id)}/publish', method: 'POST', body: {'confirm': true});
    if (data?['id'] != id || data?['status'] != 'published') {
      throw const KbmError('Periksa status draf sebelum melanjutkan.');
    }
  }
}
