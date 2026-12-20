part of 'kbm_api.dart';

bool _uuid(dynamic v) => v is String && RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$').hasMatch(v);
bool _opaque(dynamic v) => v is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(v);

bool _validCard(dynamic card, DateTime day, dynamic student, bool admin) {
  if (card is! Json || !_uuid(card['id']) || !_opaque(student) ||
      !(card['status'] == 'verified' || admin && card['status'] == 'draft')) {
    return false;
  }
  final s = card['summary'];
  return s is Json && s['from'] == (day.month <= 6 ? '2027-01-01' : '2027-07-01') &&
      s['to'] == (day.month <= 6 ? '2027-06-30' : '2027-12-31') &&
      s['student'] is Json && s['student']['student'] == student && s['student']['name'] is String &&
      grades.contains(s['student']['grade']) && s['details'] is List && (s['details'] as List).isNotEmpty &&
      (s['details'] as List).every((d) => d is Json && d['title'] is String);
}

const rubricLabels = {'accuracy':'Ketepatan', 'fluency':'Kelancaran', 'independence':'Kemandirian'};
int rubricScore(Json values) {
  if (values.length != 3 || !rubricLabels.keys.every((k) => values[k] is int && values[k] >= 1 && values[k] <= 5)) {
    throw const KbmError('Lengkapi tiga nilai rubrik.');
  }
  return (values.values.cast<int>().reduce((a,b) => a+b) / 3).round();
}

extension KbmOperations on KbmApi {
  void _require(bool condition) {
    if (!operationsEnabled || !condition) throw const KbmError('Periksa akses dan pilihan KBM.');
  }

  Future<Json> duty(String id) async {
    _require(_uuid(id) && const {'admin','guru'}.contains(owner.kbmRole));
    final data = await _call('sessions/$id/duty') as Json;
    final records = rows(data['records']);
    _require(records.every((r) => _opaque(r['teacher']) && r['in'] is String));
    if (owner.isGuru) {
      _require(records.length <= 1 && !data.containsKey('choices') && !data.containsKey('main'));
    } else {
      _require((data['main'] == null || _opaque(data['main'])) &&
          rows(data['choices']).every((c) => _opaque(c['teacher']) && c['name'] is String));
    }
    return data;
  }

  Future<void> punch(String id, {required bool finish}) async {
    _require(owner.isGuru && _uuid(id));
    final result = await _call('sessions/$id/duty', method:'PUT', body:{'action':finish ? 'out' : 'in'});
    _require(result is Json && rows(result['records']).length == 1 && (result['records'][0]['out'] != null) == finish);
  }

  Future<void> replaceMain(String id, String main, String teacher, String reason, {String? swapWith}) async {
    _require(owner.kbmRole == 'admin' && _uuid(id) && _opaque(main) && _opaque(teacher) && main != teacher &&
        reason.trim().isNotEmpty && reason.trim().runes.length <= 500 &&
        (swapWith == null || _uuid(swapWith) && swapWith != id));
    final action = swapWith == null ? 'cover' : 'swap';
    final result = await _call('sessions/$id/duty', method:'PUT', body:{'action':action,
      'main':main, 'teacher':teacher, 'reason':reason.trim(), 'swap_with':?swapWith});
    _require(result is Json && result['action'] == action);
  }

  Future<void> evidence(String id, String student, String target, {Json? rubric, String? assessment, String? task}) async {
    _require(owner.isGuru && _uuid(id) && _opaque(student) && _opaque(target));
    if (rubric != null) {
      _require(assessment == null && task == null);
      await _record(id, {'action':'assessment', 'student':student, 'target':target,
        'verified':true, 'rating':rubricScore(rubric), 'rubric':{...rubric}});
    } else {
      _require(_opaque(assessment) && (task == null || _uuid(task)));
      await _record(id, {'action':task == null ? 'remedial' : 'complete', 'student':student,
        'target':target, 'assessment':assessment, 'task':?task});
    }
  }

  Future<void> rapor(DateTime day, String student, {String? draftId, bool reviewed = false}) async {
    _require(owner.kbmRole == 'admin' && day.year == 2027 && _opaque(student) &&
        (draftId == null ? !reviewed : reviewed && _uuid(draftId)));
    final result = await _call('rapor', method:'POST', body:{'action':draftId == null ? 'draft' : 'verify',
      'student':student, 'date':day.toIso8601String().substring(0,10), 'id':?draftId});
    _require(_validCard(result, day, student, true) && (draftId == null ? result['status'] == 'draft' :
        result['status'] == 'verified' && result['id'] == draftId));
  }
}
