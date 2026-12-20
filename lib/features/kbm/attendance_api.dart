part of 'kbm_api.dart';

bool _stamp(dynamic text) {
  if (text is! String || text.length != 19) return false;
  final parsed = DateTime.tryParse('${text}Z');
  return parsed != null && parsed.toString().substring(0, 19) == text;
}

bool validCorrection(Json row, String start, String end) =>
    _stamp(start) && _stamp(end) && _stamp(row['start']) && _stamp(row['end']) &&
    start.compareTo(row['start']) >= 0 && end.compareTo(row['end']) <= 0 &&
    start.compareTo(end) < 0 && (start != row['in'] || end != row['out']);

extension KbmAttendance on KbmApi {
  Future<Json> attendance({int page = 1}) async {
    _require(const {'guru','admin'}.contains(owner.kbmRole) && page >= 1 && page <= 100000);
    final data = await _call('attendance', query: {'page':page}) as Json;
    _require(data['page'] == page && data['more'] is bool);
    for (final r in rows(data['records'])) {
      _require(_uuid(r['lesson']) && _opaque(r['version']) && _opaque(r['teacher']) &&
          _stamp(r['in']) && _stamp(r['original_in']) &&
          ['out','original_out','start','end'].every((k) => r[k] == null || _stamp(r[k])));
      for (final e in rows(r['history'])) {
        _require(_uuid(e['id']) && const {'pending','approved','rejected'}.contains(e['status']) &&
            e['reason'] is String && ['before_in','in','out','requested_at'].every((k) => _stamp(e[k])));
      }
    }
    return data;
  }

  Future<void> submitAttendance(Json row, {String? start, String? end, String? reason}) async {
    _require(owner.isGuru && _uuid(row['lesson']) && _opaque(row['version']) &&
        rows(row['history']).every((e) => e['status'] != 'pending'));
    final checkout = start == null && end == null && reason == null;
    if (checkout) {
      _require(row['out'] == null);
    } else {
      _require(start != null && end != null && validCorrection(row, start, end) &&
          reason != null && reason.trim().isNotEmpty && reason.trim().runes.length <= 500);
    }
    final result = await _call('attendance/${row['lesson']}', method:'PUT', body:{
      'version':row['version'], 'action':checkout ? 'out' : 'correct',
      if (!checkout) ...{'in':start,'out':end,'reason':reason!.trim()},
    });
    _require(checkout ? result['status'] == 'closed' && _stamp(result['out']) :
        result['status'] == 'pending' && _uuid(result['id']));
  }

  Future<void> reviewAttendance(Json event, {required bool approve, required String note}) async {
    _require(owner.kbmRole == 'admin' && _uuid(event['id']) && event['status'] == 'pending' &&
        note.trim().isNotEmpty && note.trim().runes.length <= 500);
    final result = await _call('attendance/corrections/${event['id']}', method:'PUT',
        body:{'action':approve ? 'approve' : 'reject','note':note.trim()});
    _require(result['id'] == event['id'] && result['status'] == (approve ? 'approved' : 'rejected'));
  }
}
