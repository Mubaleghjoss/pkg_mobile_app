import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../shared/widgets/message_bubble.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/pkg_ui.dart';

import '../../core/storage/session_store.dart';
import 'notification_center.dart';

class GroupMessagesScreen extends ConsumerWidget {
  const GroupMessagesScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(notificationApiProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Pesan grup'), actions: const [
        Tooltip(message: 'Hanya baca', child: Padding(padding: EdgeInsets.all(16), child: Icon(Icons.visibility_outlined))),
      ]),
      body: SafeArea(child: api == null || api.session.actor == AuthActor.ortu || api.session.isExpired
          ? const _Unavailable()
          : _History(key: ValueKey((api, id)), api: api, id: id)),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({this.retry});
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Center(child: ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.all(24),
    children: [
      const Text('Pesan tidak tersedia. Periksa koneksi dan keanggotaan grup Anda.',
          textAlign: TextAlign.center),
      if (retry != null) TextButton(onPressed: retry, child: const Text('Coba lagi')),
      TextButton(onPressed: () => context.pushReplacement('/notifications'),
          child: const Text('Buka notifikasi')),
    ],
  ));
}

class _History extends StatefulWidget {
  const _History({super.key, required this.api, required this.id});
  final NotificationApi api;
  final int id;

  @override
  State<_History> createState() => _HistoryState();
}

class _Message {
  _Message(Map row)
      : id = row['id'] as int,
        sender = row['sender_name'] as String? ?? 'Anggota',
        mine = row['is_mine'] == true,
        time = DateTime.tryParse('${row['created_at']}')?.toLocal(),
        text = row['message_type'] == 'attachment'
            ? 'Lampiran tidak tersedia di aplikasi.' : row['message'] as String? ?? '';

  final int id;
  final String sender, text;
  final bool mine;
  final DateTime? time;
}

class _HistoryState extends State<_History> {
  late final AppLifecycleListener _listener;
  List<_Message> _rows = [];
  bool _busy = false, _failed = false, _more = false;
  int _page = 0, _generation = 0;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: () => _load());
    _load();
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    if (!mounted || (append && (_busy || !_more))) return;
    final generation = ++_generation;
    final page = append ? _page + 1 : 1;
    setState(() {
      _busy = true;
      _failed = false;
      if (!append) _rows = [];
    });
    try {
      final result = await widget.api.groupMessages(widget.id, page);
      if (!mounted || generation != _generation) return;
      final meta = result['meta'] as Map;
      if (meta['current_page'] != page) throw const FormatException();
      final last = meta['last_page'] as int;
      final merged = {for (final row in _rows) row.id: row};
      for (final raw in result['data'] as List) {
        final row = _Message(raw as Map);
        merged[row.id] = row;
      }
      _rows = merged.values.toList();
      _page = page;
      _more = page < last && page < 1000000;
    } catch (_) {
      if (!mounted || generation != _generation) return;
      // A membership may have been revoked since page one.
      _rows = [];
      _failed = true;
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return _Unavailable(retry: () => _load());
    if (_busy && _rows.isEmpty) return const PkgLoadingRows(label: 'Memuat pesan grup');
    return PkgRefresh(
      onRefresh: _load,
      child: ListView.builder(
        reverse: true,
        padding: pkgPagePadding(MediaQuery.sizeOf(context).width, maxWidth: 760),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _rows.length + 1,
        itemBuilder: (_, index) {
          if (index == _rows.length) {
            if (_rows.isEmpty) return const ListTile(title: Text('Belum ada pesan.'));
            if (_busy) return const LinearProgressIndicator();
            return _more ? TextButton(onPressed: () => _load(append: true),
                child: const Text('Pesan sebelumnya')) : const SizedBox.shrink();
          }
          final row = _rows[index];
          return PkgStagger(key: ValueKey(row.id), index: index, id: ('group', widget.id, row.id),
            child: MessageBubble(mine: row.mine, sender: row.sender, time: row.time, text: row.text));
        },
      ),
    );
  }
}
