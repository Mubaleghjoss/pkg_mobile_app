import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/application/auth_controller.dart';
import '../../features/calendar/presentation/calendar_screen.dart';
import '../../features/chat/presentation/chat_screen.dart';
import '../../features/gamifikasi/application/gamifikasi_providers.dart';
import '../../features/materi/presentation/materi_screen.dart';
import '../../features/notifications/notification_center.dart';
import '../../features/ortu/presentation/ortu_monitoring_screen.dart';
import '../../features/pencapaian_pkg/pencapaian_pkg.dart';
import '../../features/presensi/presentation/face_attendance_screen.dart';
import '../../features/presensi/presentation/presensi_screen.dart';
import '../../features/tugas/presentation/tugas_riwayat_screen.dart';
import '../../features/tugas/presentation/tugas_screen.dart';
import '../../features/verifikasi/presentation/verifikasi_screen.dart';
import 'notification_focus.dart';

final notificationMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Shared by inbox rows (including read items) and notification callbacks.
Future<void> openNotification(WidgetRef ref, GoRouter router, int? id) async {
  final context = ref.context;
  final auth = ref.read(authControllerProvider);
  final session = auth.session;
  if (!auth.isAuthenticated || session == null || session.isExpired) return;
  final center = ref.read(notificationCenterProvider);
  final location = router.state.uri;
  final result = await center.open(id);
  if (result == null || !context.mounted || session.isExpired ||
      !identical(ref.read(authControllerProvider).session, session) ||
      !identical(center, ref.read(notificationCenterProvider)) ||
      (router.state.uri != location && !const {'/splash', '/login'}.contains(location.path)) ||
      ModalRoute.of(context)?.isCurrent == false) {
    return;
  }

  final target = result.notice?.target;
  final destination = notificationTarget(target, auth);
  if (destination == '/notifications') {
    openNotificationTarget(router, destination);
    if (id != null) {
      final messenger = notificationMessengerKey.currentState ?? ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(const SnackBar(content: Text(
        'Tujuan notifikasi tidak tersedia. Periksa koneksi atau buka daftar notifikasi.',
      )));
    }
    return;
  }

  // Several screens retain their providers after being popped. Never use
  // previous account/filter results as evidence that a target still exists.
  final uri = Uri.parse(destination);
  switch (uri.path) {
    case '/tugas':
      ref.invalidate(tugasTanggalProvider);
      ref.invalidate(tugasHarianProvider);
    case '/tugas/riwayat':
      ref.invalidate(tugasRiwayatFilterProvider);
      ref.invalidate(tugasRiwayatHalamanProvider);
      ref.invalidate(tugasRiwayatProvider);
      ref.invalidate(tugasRingkasanProvider);
    case '/verifikasi':
      ref.invalidate(verifikasiFilterProvider);
      ref.invalidate(verifikasiListProvider);
    case '/kalender':
      ref.invalidate(calendarInitialMonthProvider);
      ref.invalidate(calendarViewProvider);
      ref.invalidate(calendarEventsProvider);
    case '/monitoring':
      ref.invalidate(ortuRingkasanProvider);
      ref.invalidate(ortuPresensiProvider);
    case '/presensi':
      ref.invalidate(presensiListControllerProvider);
    case '/presensi-wajah':
      ref.invalidate(faceProfileStatusProvider);
    case '/poin':
      ref.invalidate(gamifikasiRingkasanProvider);
    case '/pencapaian/pkg':
      ref.invalidate(pencapaianPkgProvider(session));
    case '/chat':
      ref.invalidate(chatContactsProvider);
    default:
      if (uri.path.startsWith('/materi/')) ref.invalidate(materiDetailProvider(target!.id));
  }
  openNotificationTarget(router, destination, reopen: true);
}

void openNotificationTarget(GoRouter router, String target, {bool reopen = false}) {
  final uri = Uri.parse(target);
  final same = router.state.uri == uri;
  if (same && !reopen) return;

  // A pushed shell leaf above the inbox duplicates the keyed shell.
  final matches = router.configuration.findMatch(uri).matches;
  if (matches.isNotEmpty && matches.first.route is ShellRouteBase) {
    router.go(target);
  } else if (same) {
    router.pushReplacement(target);
  } else {
    router.push(target);
  }
}
