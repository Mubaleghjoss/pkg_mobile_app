import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/navigation/notification_navigation.dart';
import '../../app/theme.dart';
import '../../core/display_text.dart';
import '../../shared/widgets/pkg_ui.dart';
import '../../shared/motion/motion.dart';
import 'notification_center.dart';

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(notificationCenterProvider.select((c) => c.count));
    return IconButton(
      tooltip: 'Notifikasi',
      icon: Badge(label: PkgRollingNumber(count, format: (n) => n > 999 ? '999+' : '$n'), isLabelVisible: count > 0,
        child: const Icon(Icons.notifications_outlined)),
      onPressed: () => openNotificationTarget(GoRouter.of(context), '/notifications'),
    );
  }
}

class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final center = ref.watch(notificationCenterProvider);
    // Account replacement must also drop draft search, actions and timers.
    return _Inbox(key: ObjectKey(center), center: center);
  }
}

class _Inbox extends ConsumerStatefulWidget {
  const _Inbox({super.key, required this.center});
  final NotificationCenter center;

  @override
  ConsumerState<_Inbox> createState() => _InboxState();
}

class _InboxState extends ConsumerState<_Inbox> with WidgetsBindingObserver {
  NotificationCenter get center => widget.center;
  late final _search = TextEditingController(text: center.search);
  final _reflow = PkgReflow();
  Timer? _debounce, _undo;
  int? _expanded, _committing;
  ({int id, bool delete})? _pending;
  bool _saving = false;
  bool get _busy => _pending != null || _saving;
  bool get _current => mounted && identical(center, ref.read(notificationCenterProvider));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _pending != null) _cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _undo?.cancel();
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _filter({bool? unread, bool? important, String? category}) {
    _debounce?.cancel();
    if (!_current) return;
    if (unread != null || important != null || category != null) {
      FocusScope.of(context).unfocus();
      unawaited(PkgMotion.haptic(context));
    }
    final key = category ?? center.category;
    _expanded = null;
    center.filter(unread ?? center.unread, key == '' ? null : key,
      importantOnly: important ?? center.important, query: _search.text);
  }

  void _cancel() {
    _undo?.cancel();
    setState(() => _pending = null);
  }

  // A dedicated bar cannot be evicted by another SnackBar. No HTTP write
  // until it has actually been displayed; never queue competing actions.
  void _stage(Notice row, {required bool delete}) {
    if (!_current || _busy || !center.rows.contains(row) || (!delete && !row.unread)) return;
    final action = (id: row.id, delete: delete);
    unawaited(PkgMotion.haptic(context));
    FocusScope.of(context).unfocus();
    setState(() {
      _expanded = null;
      _pending = action;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_current || _pending != action || MediaQuery.accessibleNavigationOf(context)) return;
      _undo = Timer(const Duration(seconds: 7), _commit);
    });
  }

  void _commit() {
    final action = _pending;
    if (!_current || action == null) return;
    _cancel();
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _committing = action.id;
    _save(() => center.mutate(id: action.id, delete: action.delete));
  }

  Future<bool> _save(Future<bool> Function() write) async {
    if (!_current || _busy) return false;
    setState(() {
      _saving = true;
      _expanded = null;
    });
    var ok = false;
    try {
      ok = await write();
    } catch (_) {
      // Never surface transport or account details.
    }
    if (!mounted || !_current) return false;
    setState(() {
      _saving = false;
      _committing = null;
    });
    if (!ok && ModalRoute.of(context)?.isCurrent == true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Perubahan belum tersimpan. Coba lagi.'),
      ));
    }
    return ok;
  }

  void _mute(String key, bool value) => _save(() async {
    final response = await center.api!.request('/preferences', method: 'PATCH',
      data: {'thread': key, 'muted': value});
    if (!_current || (response['data']['muted_threads'] as List).contains(key) != value) return false;
    ref.invalidate(notificationPreferencesProvider);
    return true;
  });

  String _group(DateTime date) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(date, now)) return 'Hari ini';
    if (DateUtils.isSameDay(date, DateTime(now.year, now.month, now.day - 1))) return 'Kemarin';
    return DateFormat.yMMMMEEEEd('id').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final prefs = ref.watch(notificationPreferencesProvider);
    final muted = prefs.isLoading ? null : prefs.value?['muted_threads'];
    final rows = center.rows.where((row) => row.id != (_pending?.id ?? _committing)).toList();
    if (!center.loading) _reflow.retain(center.rows.map((row) => row.id));
    final pending = _pending;
    final filtered = center.search.isNotEmpty || center.important || center.unread || center.category != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Notifikasi'), actions: [
        IconButton(tooltip: 'Pengaturan notifikasi', icon: const Icon(Icons.settings_outlined),
          onPressed: () => context.push('/notifications/settings')),
      ]),
      bottomNavigationBar: pending == null ? null : Material(
        color: colors.secondaryContainer,
        child: SafeArea(top: false, minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Semantics(liveRegion: true, child: Text(pending.delete ? 'Notifikasi akan dihapus' : 'Akan ditandai dibaca',
              style: TextStyle(color: colors.onSecondaryContainer))),
            TextButton(onPressed: _commit, child: Text(pending.delete ? 'Hapus sekarang' : 'Simpan')),
            FilledButton.tonalIcon(onPressed: _cancel, icon: const Icon(Icons.undo), label: const Text('Urungkan')),
          ])),
      ),
      body: SafeArea(child: PkgRefresh(onRefresh: center.refresh,
        child: LayoutBuilder(builder: (context, box) => ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: pkgPagePadding(box.maxWidth, maxWidth: 760),
          physics: const AlwaysScrollableScrollPhysics(), children: [
            PkgHero(title: 'Kotak masuk', subtitle: '${center.count} belum dibaca'),
            Wrap(alignment: WrapAlignment.spaceBetween, children: [
              TextButton.icon(icon: const Icon(Icons.campaign_outlined), label: const Text('Pengumuman'),
                onPressed: () => context.push('/announcements')),
              PkgAsyncButton(label: 'Tandai semua dibaca',
                onPressed: center.count == 0 || _busy ? null : () => _save(() => center.mutate())),
            ]),
            TextField(controller: _search, textInputAction: TextInputAction.search,
              maxLength: 100, decoration: InputDecoration(labelText: 'Cari notifikasi', counterText: '',
                prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(),
                suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Hapus pencarian',
                  onPressed: () { _search.clear(); _filter(); }, icon: const Icon(Icons.close))),
              onSubmitted: (_) => _filter(), onChanged: (_) {
                setState(() {});
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), () => _filter());
              }),
            const SizedBox(height: 8),
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              FilterChip(label: const Text('Belum dibaca'), selected: center.unread,
                onSelected: (v) => _filter(unread: v)),
              FilterChip(label: const Text('Penting'), selected: center.important,
                avatar: const Icon(Icons.star_outline), onSelected: (v) => _filter(important: v)),
              PopupMenuButton<String>(tooltip: 'Pilih kategori', initialValue: center.category ?? '',
                itemBuilder: (_) => [
                  const PopupMenuItem(value: '', child: Text('Semua kategori')),
                  for (final e in categories.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
                ], onSelected: (v) => _filter(category: v),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Wrap(children: [
                  Text(categories[center.category] ?? 'Semua kategori'), const Icon(Icons.arrow_drop_down),
                ]))),
            ]),
            if (center.loading && rows.isEmpty) const _Skeleton()
            else if (center.loading || _saving) const LinearProgressIndicator(),
            if (center.error != null) ListTile(title: Text(center.error!), trailing: IconButton(
              tooltip: 'Coba lagi', icon: const Icon(Icons.refresh), onPressed: center.refresh)),
            if (rows.isEmpty && !_busy && !center.loading && center.error == null)
              Padding(padding: const EdgeInsets.symmetric(vertical: 32), child: Column(children: [
                Icon(Icons.inbox_outlined, size: 48, color: colors.primary),
                const SizedBox(height: 12),
                Text(filtered ? 'Tidak ada hasil yang cocok.' : 'Tidak ada notifikasi.'),
                if (filtered) TextButton(onPressed: () {
                  _search.clear();
                  _filter(unread: false, important: false, category: '');
                }, child: const Text('Atur ulang filter')),
              ])),
            for (var i = 0; i < rows.length; i++) ...[
              if (i == 0 || !DateUtils.isSameDay(rows[i - 1].date, rows[i].date))
                Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: PkgSectionTitle(_group(rows[i].date))),
              PkgReflowItem(key: ValueKey(rows[i].id), list: _reflow, id: rows[i].id, index: i,
                child: PkgStagger(index: i, id: ('notice', rows[i].id),
                  child: PkgPress(enabled: !_busy, child: _card(rows[i], muted is List ? muted : null)))),
            ],
            if (center.more && !center.loading) TextButton(onPressed: () => center.refresh(append: true),
              child: const Text('Muat lagi')),
          ],
        )),
      )),
    );
  }

  Widget _card(Notice row, List? muted) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final expanded = _expanded == row.id;
    void toggle() => setState(() => _expanded = expanded ? null : row.id);
    void open() => openNotification(ref, GoRouter.of(context), row.id);
    final action = switch (row.target?.type) {
      'chat_group' => 'Buka grup',
      'chat_pamong' || 'chat_siswa' => 'Buka percakapan',
      'announcement' => 'Baca pengumuman',
      'material' => 'Lihat materi',
      'rpp' => 'Lihat RPP',
      'task' => 'Lihat tugas',
      'submission' => 'Lihat pengumpulan',
      'verification' => 'Lihat hasil verifikasi',
      'attendance_record' || 'attendance_schedule' => 'Lihat presensi',
      'teaching_period' => 'Buka kalender',
      'achievement' => 'Lihat pencapaian',
      'streak' => 'Lihat poin',
      _ => 'Periksa tujuan',
    };
    final icon = switch (row.category) {
      'chat' => Icons.forum_outlined,
      'announcement' => Icons.campaign_outlined,
      'task' => Icons.assignment_outlined,
      'submission' => Icons.outbox_outlined,
      'verification' => Icons.verified_outlined,
      'attendance' => Icons.fact_check_outlined,
      'reminder' => Icons.alarm,
      'material' => Icons.menu_book_outlined,
      'achievement' => Icons.emoji_events_outlined,
      _ => Icons.notifications_outlined,
    };
    Widget background(bool delete) => Container(
      alignment: delete ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20),
        color: delete ? colors.errorContainer : colors.primaryContainer),
      child: Icon(delete ? Icons.delete_outline : Icons.mark_email_read_outlined,
        color: delete ? colors.onErrorContainer : colors.onPrimaryContainer));
    return Dismissible(key: ValueKey(row.id),
      direction: _busy ? DismissDirection.none : row.unread ? DismissDirection.horizontal : DismissDirection.endToStart,
      background: background(false), secondaryBackground: background(true),
      confirmDismiss: (direction) async {
        _stage(row, delete: direction == DismissDirection.endToStart);
        return false; // Visibility belongs to pending state, not Dismissible.
      },
      child: Card.filled(margin: const EdgeInsets.symmetric(vertical: 5), clipBehavior: Clip.antiAlias,
        color: row.unread ? colors.primaryContainer.withValues(alpha: .48) : colors.surfaceContainerLow,
        child: InkWell(onTap: _busy ? null : open, onLongPress: _busy ? null : toggle,
          child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(backgroundColor: row.important ? PkgTheme.gold : colors.primary,
                  foregroundColor: row.important ? Colors.black : colors.onPrimary, child: Icon(icon)),
                const SizedBox(width: 12),
                Expanded(child: Text('${categories[row.category] ?? 'Lainnya'} · ${DateFormat.Hm('id').format(row.date)}',
                  style: theme.textTheme.labelLarge)),
                IconButton(tooltip: 'Tindakan notifikasi', isSelected: expanded,
                  onPressed: _busy ? null : toggle, icon: const Icon(Icons.more_vert)),
              ]),
              const SizedBox(height: 6),
              if (row.important || row.unread) Wrap(spacing: 12, children: [
                if (row.important) const Text('★ Penting', style: TextStyle(fontWeight: FontWeight.bold)),
                if (row.unread) Text('● Belum dibaca', style: TextStyle(color: colors.primary)),
              ]),
              Text(displayText(row.title), style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: row.unread ? FontWeight.bold : FontWeight.w500)),
              Text(displayText(row.body), style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
              const SizedBox(height: 10),
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                Text(action, style: theme.textTheme.labelLarge?.copyWith(color: colors.primary)),
                Icon(Icons.arrow_forward, color: colors.primary, size: 18),
              ]),
              if (expanded) ...[
                const Divider(),
                Wrap(children: [
                  if (row.unread) TextButton(onPressed: () => _stage(row, delete: false), child: const Text('Tandai dibaca')),
                  if (muted != null && row.thread != null) TextButton(
                    onPressed: () => _mute(row.thread!, !muted.contains(row.thread)),
                    child: Text(muted.contains(row.thread) ? 'Aktifkan push percakapan' : 'Bisukan push percakapan')),
                  TextButton(onPressed: () => _stage(row, delete: true),
                    child: Text('Hapus', style: TextStyle(color: colors.error))),
                ]),
              ],
            ])),
        ),
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(label: 'Memuat notifikasi', liveRegion: true, child: Column(children: [
      for (var i = 0; i < 3; i++) Card.filled(child: Padding(padding: const EdgeInsets.all(16),
        child: Row(children: [
          CircleAvatar(backgroundColor: colors.surfaceContainerHighest), const SizedBox(width: 16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final width in [.5, 1.0, .75]) FractionallySizedBox(widthFactor: width,
              child: const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: PkgSkeleton(height: 12))),
          ])),
        ]))),
    ]));
  }
}
