import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation/notification_focus.dart';
import '../../features/notifications/notification_center.dart';
import 'pkg_ui.dart';

const _labels = {
  'attendance_record': 'Presensi anak hari ini',
  'attendance_schedule': 'Jam presensi',
  'teaching_period': 'Jadwal mengajar Anda',
  'rpp': 'Jadwal RPP Anda',
};

String? scheduleDetail(NoticeTarget target, Map response) {
  final data = response['data'];
  if (!_labels.containsKey(target.type) || target.id <= 0 || data is! Map ||
      data['type'] != target.type || data['id'] is! int || data['id'] != target.id) {
    return null;
  }
  final text = data['detail'];
  return text is String && text.trim().isNotEmpty ? text.trim() : null;
}

/// A new page gets a new request even when the same notification is reopened.
class ScheduleFocus extends ConsumerWidget {
  const ScheduleFocus({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = NotificationFocus.maybeOf(context);
    if (target == null || !_labels.containsKey(target.type)) return child;
    final api = ref.watch(notificationApiProvider);
    return Column(children: [
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .32),
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: _Timing(key: ValueKey((api, target)), target: target, api: api),
        ),
      ),
      Expanded(child: child),
    ]);
  }
}

class _Timing extends StatefulWidget {
  const _Timing({super.key, required this.api, required this.target});
  final NotificationApi? api;
  final NoticeTarget target;
  @override
  State<_Timing> createState() => _TimingState();
}

class _TimingState extends State<_Timing> {
  late Future<String?> _result = _fetch();
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: () {
      if (mounted) setState(() => _result = _fetch());
    });
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  Future<String?> _fetch() async {
    final target = widget.target;
    final api = widget.api;
    if (api == null) return null;
    final response = await api.request('/context/${target.type}/${target.id}');
    if (!mounted || target != widget.target || !await api.current()) return null;
    return scheduleDetail(target, response);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const LinearProgressIndicator();
      if (snapshot.hasData) {
        return PkgHero(title: _labels[widget.target.type]!, subtitle: snapshot.data);
      }
      return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
        const Text('Detail tidak tersedia atau sudah kedaluwarsa. Ringkasan tetap dapat dilihat di bawah.'),
        Wrap(children: [
          TextButton(onPressed: () => setState(() => _result = _fetch()), child: const Text('Coba lagi')),
          TextButton(onPressed: () => context.push('/notifications'), child: const Text('Buka notifikasi')),
        ]),
      ])));
    },
  );
}
