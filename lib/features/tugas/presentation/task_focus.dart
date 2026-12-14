import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/navigation/notification_focus.dart';
import '../../../app/providers.dart';
import '../../../core/network/paginated.dart';
import '../../../core/storage/session_store.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../auth/application/auth_controller.dart';
import '../../notifications/notification_center.dart';
import '../../verifikasi/data/verifikasi_models.dart';
import '../../verifikasi/data/verifikasi_repository.dart';
import '../data/tugas_pkg.dart';
import '../data/tugas_repository.dart';

/// Never infer a target from position, task ID, or a persisted list filter.
Future<T?> findChecklist<T>({
  required int id,
  required Future<Paginated<T>?> Function(int) load,
  required int Function(T) rowId,
  required Future<bool> Function() current,
}) async {
  final seen = <int>{};
  int? last;
  for (var page = 1; id > 0 && await current(); page++) {
    final result = await load(page);
    if (result == null || result.meta.currentPage != page ||
        result.meta.lastPage < page || !await current()) {
      return null;
    }
    last ??= result.meta.lastPage;
    final before = seen.length;
    for (final item in result.items) {
      final key = rowId(item);
      if (key == id) return item;
      if (key > 0) seen.add(key);
    }
    if (page >= last || !result.meta.hasMore || seen.length == before) break;
  }
  return null;
}

typedef _Request = ({NoticeTarget target, AuthSession session, Object visit});

final _detail = FutureProvider.autoDispose.family<Object?, _Request>((ref, request) async {
  final target = request.target;
  final session = request.session;
  final store = ref.watch(sessionStoreProvider);
  final dio = ref.watch(dioProvider);
  final snapshot = await store.readSnapshot();
  if (snapshot == null || !identical(snapshot.session, session)) return null;
  Future<bool> current() async => snapshot.isSameSession(await store.readSnapshot()) &&
      ref.mounted && !session.isExpired &&
      identical(ref.read(authControllerProvider).session, session);
  if (!await current()) return null;
  if (target.type == 'submission' && session.actor == AuthActor.staff) {
    final repo = VerifikasiRepository(dio, snapshot: snapshot);
    final item = await findChecklist<VerifikasiItem>(
      id: target.id,
      current: current,
      rowId: (item) => item.id,
      load: (page) async {
        final result = await repo.list(page: page, perPage: 50, status: 'unverified');
        return result.ok ? result.data?.page : null;
      },
    );
    return item != null && !item.isVerified ? item : null;
  }
  if (!session.actor.isGenerus) return null;
  final repo = TugasRepository(dio, snapshot: snapshot);
  if (target.type == 'task') {
    // Omit date so the server selects today's active tasks in its timezone.
    final result = await repo.harian();
    final data = result.data;
    if (!result.ok || data == null || !await current()) return null;
    for (final task in data.items) {
      if (task.id == target.id) return (task: task, meta: data.meta);
    }
  } else if (target.type == 'verification' ||
      (target.type == 'submission' && session.actor == AuthActor.ortu)) {
    return findChecklist<TugasChecklist>(
      id: target.id,
      current: current,
      rowId: (item) => item.id,
      load: (page) async {
        final result = await repo.history(page: page, perPage: 50);
        return result.ok ? result.data : null;
      },
    );
  }
  return null;
}, retry: (_, _) => null);

/// A routed detail, not a dialog: stale async completions cannot push a new
/// route after Back. A new visit never borrows an earlier visit's result.
class TaskFocus extends ConsumerStatefulWidget {
  const TaskFocus({super.key, required this.title, required this.path,
    required this.builder, this.busy = false});

  final String title;
  final String path;
  final Widget Function(Object, VoidCallback) builder;
  final bool busy;

  @override
  ConsumerState<TaskFocus> createState() => _TaskFocusState();
}

class _TaskFocusState extends ConsumerState<TaskFocus> {
  final _visit = Object();
  late final AuthSession? _session;

  @override
  void initState() {
    super.initState();
    _session = ref.read(authControllerProvider).session;
  }

  @override
  Widget build(BuildContext context) {
    final target = NotificationFocus.maybeOf(context);
    final session = _session;
    final auth = ref.watch(authControllerProvider);
    if (session == null || !identical(session, auth.session) || !auth.isAuthenticated ||
        session.isExpired || target == null) {
      return Center(child: TextButton(
        onPressed: () => context.go('/notifications'),
        child: const Text('Sesi berubah. Kembali ke notifikasi'),
      ));
    }
    final provider = _detail((target: target, session: session, visit: _visit));
    final result = ref.watch(provider);
    final value = result.asData?.value;
    void close() {
      if (!mounted || !identical(ref.read(authControllerProvider).session, session)) return;
      if (widget.path == '/tugas/riwayat') {
        context.pushReplacement(widget.path);
      } else {
        context.go(widget.path);
      }
    }
    return SafeArea(top: false, child: AbsorbPointer(
      absorbing: widget.busy,
      child: ListView(
        padding: pkgPagePadding(MediaQuery.sizeOf(context).width, maxWidth: 680),
        children: [
          PkgHero(title: widget.title, subtitle: 'Dari notifikasi'),
          const SizedBox(height: 16),
          if (result.isLoading || widget.busy)
            const LinearProgressIndicator(semanticsLabel: 'Memuat detail')
          else if (result.hasError || value == null) ...[
            const Text('Detail tidak tersedia. Data mungkin sudah berubah atau akses berakhir.'),
            TextButton(onPressed: () => ref.invalidate(provider), child: const Text('Coba lagi')),
          ] else
            widget.builder(value, close),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: close, child: const Text('Lihat daftar')),
          TextButton(onPressed: () {
            if (widget.path == '/tugas/riwayat') {
              context.pushReplacement('/notifications');
            } else {
              context.push('/notifications');
            }
          },
            child: const Text('Kembali ke notifikasi')),
        ],
      ),
    ));
  }
}
