part of 'kbm_api.dart';

String roomName(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ');
bool _short(dynamic value, int limit) => value is String && value.trim().isNotEmpty &&
    value.runes.length <= limit && !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value);

bool validInventory(dynamic rooms) {
  final seen = <String>{};
  return rooms is List && rooms.length <= 60 && rooms.every((r) => r is Json &&
      r.length == 2 && _short(r['name'], 60) && seen.add(roomName(r['name']).toLowerCase()) &&
      r['capacity'] is int && r['capacity'] >= 1 && r['capacity'] <= 1000);
}

List<String> referenceTypes(Json target) {
  final guide = target['rubric_guide'];
  final domain = guide is Json ? guide['domain'] : target['pos'];
  return [if (domain != 'hadits') 'ayat', if (!{'quran','tajwid'}.contains(domain)) 'hadits', 'bab'];
}

bool validReference(Json value, Json target) => value.length == 5 &&
    referenceTypes(target).contains(value['type']) && _short(value['source'],160) &&
    _short(value['context'],100) && value['from'] is int && value['to'] is int &&
    value['from'] > 0 && value['from'] <= value['to'] &&
    value['to'] <= (value['type'] == 'ayat' ? 286 : 999999);

bool academicTarget(Json target) => _opaque(target['key']);

Map<String,String> criteriaFor(Json target) {
  final guide = target['rubric_guide'];
  final criteria = guide is Json ? guide['criteria'] : null;
  return {for (final e in rubricLabels.entries) e.key:
    criteria is Json && _short(criteria[e.key], 240) ? displayText(criteria[e.key]) : e.value};
}

bool _academic(Json data) => const ['rooms','room','room_locks','reference','references'].any(data.containsKey);

bool _validPatch(Json body, Json? previous) {
  if (!operationsEnabled || body.containsKey('room_locks') || body.containsKey('references')) return false;
  if (body.containsKey('rooms')) {
    return !body.containsKey('from_draft') && !body.containsKey('room') &&
        !body.containsKey('reference') && validInventory(body['rooms']);
  }
  if (previous == null || previous['status'] != 'draft' || !_uuid(previous['id']) ||
      body['from_draft'] != previous['id'] || body.length != 2) {
    return false;
  }
  final sessions = rows(previous['sessions']);
  final room = body['room'];
  if (room is Json) {
    return room.length == 2 && room.containsKey('name') && _short(room['slot'],60) &&
        sessions.any((s) => s['editable'] == true && s['slot'] == room['slot']) &&
        validInventory(previous['rooms']) && rows(previous['rooms']).any((r) =>
            room['name'] == null || r['name'] == room['name']);
  }
  final ref = body['reference'];
  if (ref is! Json || ref.length != 2 || !ref.containsKey('value') || !_opaque(ref['target'])) return false;
  final refs = previous['references'];
  final value = ref['value'];
  if (value != null && refs is Map && refs.length >= 600 && !refs.containsKey(ref['target'])) return false;
  return sessions.expand((s) => rows(s['targets'])).any((t) => t['key'] == ref['target'] &&
      (value == null || value is Json && validReference(value,t)));
}

bool _checkedRooms(Json data, {required bool publishing}) {
  final rooms = data['rooms'];
  if (rooms == null || rooms is List && rooms.isEmpty) return true;
  if (!validInventory(rooms)) return false;
  final limit = data['capacity'] ?? 1000;
  final locks = data['room_locks'];
  final remaining = locks is Map ? locks.keys.toSet() : <dynamic>{};
  if (locks != null && locks is! Map && !(locks is List && locks.isEmpty)) return false;
  return limit is int && limit > 0 && limit <= 1000 && data['sessions'] is List &&
      (data['sessions'] as List).isNotEmpty && rows(data['sessions']).every((s) {
    final count = s['headcount'];
    final room = s['room'];
    if (count is! int || count < 0 || !_short(s['slot'],60) || !s.containsKey('room')) return false;
    if (remaining.remove(s['slot']) && (room is! Json || room['name'] != locks[s['slot']])) return false;
    if (room == null) return !publishing;
    return room is Json && room['capacity'] is int && (!publishing || count <= room['capacity']) &&
        rows(rooms).any((r) => r['name'] == room['name'] && room['capacity'] ==
            (r['capacity'] as int).clamp(1,limit));
  }) && remaining.isEmpty;
}

bool _echoed(Json plan, Json? previous, Json result) {
  if (_academic(plan) && (!_uuid(result['id']) || result['id'] == previous?['id'] || result['status'] != 'draft')) {
    return false;
  }
  final rooms = plan['rooms'] ?? previous?['rooms'];
  if (rooms is List && rooms.isNotEmpty) {
    final returned = result['rooms'];
    if (returned is! List || returned.length != rooms.length || !_checkedRooms(result, publishing:false)) return false;
    for (final (i,r) in rooms.indexed) {
      if (returned[i]['name'] != roomName(r['name']) || returned[i]['capacity'] != r['capacity']) return false;
    }
  }
  final lock = plan['room'];
  if (lock != null) {
    final locks = result['room_locks'];
    return (locks is Map ? locks[lock['slot']] : null) == lock['name'];
  }
  final ref = plan['reference'];
  if (ref != null) {
    final units = rows(result['sessions']).expand((s) => rows(s['targets'])).where((t) => t['key'] == ref['target']);
    final value = ref['value'];
    return units.isNotEmpty && units.every((t) {
      final actual = t['reference'];
      return value == null ? actual == null : actual is Json && actual['status'] == 'manual' &&
          (value as Json).entries.every((e) => actual[e.key] == e.value);
    });
  }
  return true;
}
