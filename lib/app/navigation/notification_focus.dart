import 'package:flutter/widgets.dart';

import '../../core/storage/session_store.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/notifications/notification_center.dart';
import 'navigation_policy.dart';

int? notificationId(String route) {
  final match = RegExp(r'^/notifications/([1-9][0-9]{0,18})$').firstMatch(route);
  return match == null ? null : int.tryParse(match[1]!);
}

/// Only call with a fresh authenticated detail. Never use category, legacy
/// thread/announcement keys, or a route supplied by either server or push.
String notificationTarget(NoticeTarget? target, AuthState auth) {
  final session = auth.session;
  if (!auth.isAuthenticated || session == null || session.isExpired ||
      target == null || target.id <= 0) {
    return '/notifications';
  }
  final policy = NavigationPolicy(auth);
  final actor = session.actor;
  final id = target.id;
  final path = switch (target.type) {
    'task' => policy.isStaff ? '/kalender' : '/tugas',
    'submission' when policy.isStaff => '/verifikasi',
    'submission' when policy.isParent => '/tugas/riwayat',
    'verification' when actor.isGenerus => '/tugas/riwayat',
    'attendance_record' when policy.isParent => '/monitoring',
    'attendance_schedule' when policy.isParent => '/monitoring',
    'attendance_schedule' when policy.isStaff && policy.canOpenAttendance => '/presensi',
    'attendance_schedule' when actor == AuthActor.siswa => '/presensi-wajah',
    'attendance_schedule' || 'teaching_period' when policy.isStaff => '/kalender',
    'material' => '/materi/$id',
    'rpp' when policy.isStaff => '/materi/$id',
    'achievement' when actor.isGenerus => '/pencapaian/pkg',
    'streak' when actor == AuthActor.siswa => '/poin',
    'announcement' => '/announcements/$id',
    'chat_pamong' when actor == AuthActor.siswa => '/chat',
    'chat_siswa' when policy.isStaff => '/chat',
    'chat_group' when !policy.isParent => '/chat/group/$id',
    _ => null,
  };
  if (path == null || policy.redirectAuthenticated(path) != null) return '/notifications';
  if (path == '/chat') {
    return Uri(path: path, queryParameters: {'thread': '${target.type.substring(5)}:$id'}).toString();
  }
  if (path.startsWith('/announcements/') || path.startsWith('/chat/group/')) return path;
  return Uri(path: path, queryParameters: {'focus': target.type, 'focusId': '$id'}).toString();
}

/// Page-local hint, not authority. Ignore mismatched paths, roles, duplicate
/// parameters and malformed IDs, including hand-built deep links.
class NotificationFocus extends InheritedWidget {
  const NotificationFocus._(this.target, {required super.child, required super.key});
  final NoticeTarget target;

  static NoticeTarget? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NotificationFocus>()?.target;

  static Widget wrap(Uri uri, AuthState auth, Widget child) {
    final params = uri.queryParametersAll;
    if (params['focus']?.length != 1 || params['focusId']?.length != 1) return child;
    final type = params['focus']!.single;
    final raw = params['focusId']!.single;
    final id = int.tryParse(raw);
    if (id == null || id < 1 || '$id' != raw) return child;
    final target = (type: type, id: id);
    final expected = Uri.parse(notificationTarget(target, auth));
    if (expected.path != uri.path || expected.queryParameters['focus'] != type) return child;
    return NotificationFocus._(target, key: ValueKey(uri), child: child);
  }

  @override
  bool updateShouldNotify(NotificationFocus oldWidget) => target != oldWidget.target;
}
