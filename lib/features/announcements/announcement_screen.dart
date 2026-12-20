import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/api_config.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/display_text.dart';
import '../../shared/widgets/pkg_ui.dart';
import '../../shared/motion/motion.dart';
import '../materi/presentation/admin_pdf_picker.dart';
import '../notifications/notification_center.dart';
import 'announcement_repository.dart';

part 'announcement_admin.dart';

class AnnouncementScreen extends ConsumerWidget {
  const AnnouncementScreen({super.key, this.id, this.admin = false});
  final int? id;
  final bool admin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(announcementRepositoryProvider);
    if (repo == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Silakan masuk kembali.')));
    }
    return _Announcements(key: ValueKey((repo, admin, id)), repo: repo, admin: admin, id: id);
  }
}

String _error(Object e) => e is AnnouncementFailure ? e.message : 'Gagal memproses. Periksa koneksi dan coba lagi.';

String _date(dynamic value) {
  final date = DateTime.tryParse('$value')?.toUtc().add(const Duration(hours: 7));
  return date == null ? '' : '${date.toString().substring(0, 16)} WIB';
}

String _status(Map item) => switch (item['state']) {
  'draft' => 'Draf', 'scheduled' => 'Terjadwal', 'published' => 'Terbit',
  'expired' => 'Kedaluwarsa', 'missed' => 'Jadwal terlewat',
  _ => item['read_at'] == null ? 'Belum dibaca' : 'Dibaca',
};

Future<bool> _confirm(BuildContext context, String action, String message) async =>
    await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('$action?'), content: SingleChildScrollView(child: Text(message)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    )) ?? false;

class _Announcements extends ConsumerStatefulWidget {
  const _Announcements({super.key, required this.repo, required this.admin, this.id});
  final AnnouncementRepository repo;
  final bool admin;
  final int? id;

  @override
  ConsumerState<_Announcements> createState() => _AnnouncementsState();
}

class _AnnouncementsState extends ConsumerState<_Announcements> {
  late int? id = widget.id;
  bool busy = false, unread = false, editing = false;
  int page = 1, last = 1, count = 0;
  List<Map> rows = [];
  Map? detail, stats;
  String? error;
  bool get admin => widget.admin;
  AnnouncementRepository get repo => widget.repo;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy || !mounted) return;
    setState(() {busy = true; error = null;});
    try {
      await task();
    } catch (e) {
      error = _error(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> markRead() async {
    await repo.read(id);
    if (!mounted) return;
    detail?['read_at'] = DateTime.now().toIso8601String();
    await ref.read(notificationCenterProvider).refresh();
  }

  Future<void> fetchList() async {
    final result = await repo.page(page, admin: admin, unread: unread);
    final meta = admin ? result : result['meta'] as Map;
    last = meta['last_page'] as int;
    count = meta['unread_count'] as int? ?? 0;
    if (page > last && last > 0 && mounted) {
      page = last;
      return fetchList();
    }
    rows = (result['data'] as List).cast<Map>();
  }

  Future<void> load() => run(() async {
    if (id == null) return fetchList();
    detail = stats = null;
    final item = await repo.detail(id!, admin: admin);
    if (!mounted) return;
    if (item['id'] != id) throw const AnnouncementFailure('Pengumuman tidak tersedia.');
    setState(() => detail = item);
    if (admin) {
      stats = await repo.stats(id!);
    } else if (item['read_at'] == null) {
      await markRead();
    }
  });

  void changePage(int next) {
    page = next;
    rows = [];
    load();
  }

  void closeAdmin() {
    setState(() {
      editing = false;
      detail = stats = null;
      id = null;
    });
    changePage(page);
  }

  Future<void> open(int next) async {
    if (admin) {
      id = next;
      await load();
    } else {
      await context.push('/announcements/$next');
      if (mounted) await load();
    }
  }

  Future<void> viewFile(bool pdf) => run(() async {
    final data = await repo.attachment(id!, admin: admin, pdf: pdf);
    if (!mounted) return;
    final image = MemoryImage(data);
    try {
      await Navigator.of(context).push(pkgRoute<void>(context, builder: (_) => Consumer(
        builder: (context, ref, _) => Scaffold(
          appBar: AppBar(title: const Text('Lampiran')),
          body: ref.watch(announcementRepositoryProvider) != repo
            ? const Center(child: Text('Sesi berubah.'))
            : pdf ? PdfViewer.data(data, sourceName: 'announcement-${identityHashCode(data)}')
            : Center(child: InteractiveViewer(child: Image(image: image,
                errorBuilder: (_, _, _) => const Text('Gambar tidak valid.')))),
        ),
      )));
    } finally {
      if (!pdf) await image.evict();
    }
  });

  @override
  Widget build(BuildContext context) {
    if (editing) {
      return _Editor(repo: repo, item: detail, cancel: () => setState(() => editing = false),
        saved: (item) {
          if (id == null) page = 1;
          setState(() { editing = false; detail = item; id = item['id']; });
          load();
        });
    }
    final nested = admin && id != null && widget.id == null;
    return PopScope(
      canPop: !nested,
      onPopInvokedWithResult: (popped, _) { if (!popped && !busy) closeAdmin(); },
      child: Scaffold(
        appBar: AppBar(
          leading: nested ? BackButton(onPressed: () { if (!busy) closeAdmin(); }) : null,
          title: Text(admin ? 'Kelola pengumuman' : 'Pengumuman'),
          actions: [IconButton(tooltip: 'Muat ulang', onPressed: busy ? null : load, icon: const Icon(Icons.refresh))],
        ),
        body: PkgRefresh(onRefresh: load, child: ListView(
          key: ValueKey((page, unread, id)), physics: const AlwaysScrollableScrollPhysics(),
          padding: pkgPagePadding(MediaQuery.sizeOf(context).width, maxWidth: 760), children: [
            if (busy && id != null && detail == null)
              PkgHeroLink(tag: ('announcement', admin, id), child: const PkgSkeleton(height: 120))
            else if (busy && id == null && rows.isEmpty)
              Semantics(label: 'Memuat pengumuman', child: const PkgSkeleton(height: 80))
            else if (busy) const LinearProgressIndicator(),
            if (error != null) ListTile(title: Text(error!), trailing: TextButton(onPressed: load, child: const Text('Coba lagi'))),
            if (id == null) ...listing() else if (detail != null) ...article(detail!)
            else if (!admin && error != null)
              TextButton(onPressed: () => context.pushReplacement('/notifications'), child: const Text('Buka notifikasi')),
          ],
        )),
      ),
    );
  }

  List<Widget> listing() => [
    PkgHero(title: admin ? 'Pusat publikasi' : 'Kabar terbaru',
      subtitle: admin ? 'Tinjau draf, jadwal, dan penerima.' : 'Informasi untuk Anda dan keluarga.'),
    const SizedBox(height: 12),
    if (admin) FilledButton.icon(onPressed: busy ? null : () => setState(() => editing = true),
        icon: const Icon(Icons.add), label: const Text('Buat draf'))
    else Wrap(spacing: 8, children: [
      FilterChip(label: PkgRollingNumber(count, format: (n) => 'Belum dibaca ($n)'), selected: unread,
        onSelected: busy ? null : (v) {
          PkgMotion.haptic(context);
          unread = v;
          changePage(1);
        }),
      TextButton(onPressed: busy || count == 0 ? null : () async {
        if (await _confirm(context, 'Tandai semua dibaca', 'Termasuk pengumuman di halaman lain.')) {
          await run(() async { await markRead(); page = 1; await fetchList(); });
        }
      }, child: const Text('Tandai semua dibaca')),
    ]),
    if (rows.isEmpty && !busy && error == null) const Center(child: Text('Tidak ada pengumuman.')),
    for (final (index, row) in rows.indexed)
      PkgStagger(key: ValueKey(row['id']), id: ('announcement', admin, row['id']), index: index,
        child: PkgPress(enabled: !busy, child: PkgHeroLink(tag: ('announcement', admin, row['id']),
        child: Card(child: ListTile(
      onTap: busy ? null : () => open(row['id'] as int),
      leading: CircleAvatar(child: Icon(row['priority'] == 'important' ? Icons.priority_high :
          admin ? Icons.campaign_outlined : row['read_at'] == null ? Icons.mark_email_unread_outlined : Icons.drafts_outlined)),
      title: Text(displayText('${row['title']}'), style: TextStyle(fontWeight: !admin && row['read_at'] == null ? FontWeight.bold : null)),
      subtitle: Text('${row['priority'] == 'important' ? 'Penting • ' : ''}${_status(row)}\n${_date(row['published_at'] ?? row['publish_at'] ?? row['created_at'])}'),
      trailing: Icon(row['has_image'] == true || row['has_pdf'] == true ? Icons.attach_file : Icons.chevron_right),
    ))))),
    if (last > 1 || page > 1) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      IconButton(tooltip: 'Sebelumnya', onPressed: busy || page <= 1 ? null : () => changePage(page - 1), icon: const Icon(Icons.chevron_left)),
      Text('$page / $last'),
      IconButton(tooltip: 'Berikutnya', onPressed: busy || page >= last ? null : () => changePage(page + 1), icon: const Icon(Icons.chevron_right)),
    ]),
  ];

  List<Widget> article(Map item) {
    final link = announcementLink('${item['link']}');
    return [
      PkgHeroLink(tag: ('announcement', admin, id), child: Material(type: MaterialType.transparency,
        child: PkgHero(title: displayText('${item['title']}'), subtitle: '${item['priority'] == 'important' ? 'Penting • ' : ''}${_status(item)}'))),
      const SizedBox(height: 16),
      if (item['published_at'] != null || item['publish_at'] != null) Text('Terbit: ${_date(item['published_at'] ?? item['publish_at'])}'),
      if (item['expires_at'] != null) Text('Berakhir: ${_date(item['expires_at'])}'),
      const Divider(height: 32), SelectableText(displayText('${item['body']}'), style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.55)),
      const SizedBox(height: 16),
      if (!ApiConfig.staging && link != null) TextButton.icon(icon: const Icon(Icons.open_in_new), label: Text('Buka di browser: $link'),
        onPressed: busy ? null : () => run(() async {
          try {
            await const MethodChannel('pkgenerus/announcements').invokeMethod<void>('openLink', link.toString());
          } on Exception {
            throw const AnnouncementFailure('Browser tidak tersedia.');
          }
        })),
      if (item['has_image'] == true) OutlinedButton(onPressed: busy ? null : () => viewFile(false), child: const Text('Lihat gambar')),
      if (item['has_pdf'] == true) OutlinedButton(onPressed: busy ? null : () => viewFile(true), child: const Text('Lihat PDF')),
      if (admin) ...[
        const Divider(), Text('Penerima: ${_audienceLabel(item['audience'])}'),
        if (item['state'] == 'draft') ...[
          OutlinedButton(onPressed: busy ? null : () => setState(() => editing = true), child: const Text('Edit draf')),
          _Publish(key: ObjectKey(item), item: item, busy: busy, run: run, repo: repo,
            published: (result) async {
              setState(() { detail = result; stats = null; });
              stats = await repo.stats(id!);
            }),
        ],
        if (stats != null) ..._statistics(stats!),
      ],
    ];
  }
}
