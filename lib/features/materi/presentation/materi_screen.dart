import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/navigation/navigation_policy.dart';
import '../../auth/application/auth_controller.dart';
import 'admin_materi_screen.dart';
import '../../../core/network/paginated.dart';
import '../../../shared/motion/motion.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../data/materi.dart';

typedef _MateriQuery = ({String? group, String search, int? folderId, int page});

/// Daftar folder materi untuk chip filter.
///
/// `GET /materi/folders` mengembalikan SEMUA folder termasuk yang kosong (di
/// data nyata: 34 folder, hanya 1 berisi materi). Menampilkan semuanya membuat
/// baris chip jadi sampah, jadi folder tanpa materi disaring. Kalau backend
/// tidak mengirim `materi_count`, seluruh folder tetap ditampilkan.
final materiFoldersProvider =
    FutureProvider.family<List<MateriFolder>, String?>((ref, group) async {
  ref.watch(authControllerProvider.select((a) => a.session));
  final result = await ref.watch(materiRepositoryProvider).folders();
  if (!result.ok || result.data == null) {
    throw Exception(result.error ?? 'Gagal memuat folder materi');
  }
  final all = result.data!;
  final roots = all.where((f) => f.parentId == null && f.name == group).map((f) => f.id).toSet();
  final ids = roots.length == 1 ? roots : <int>{};
  var previous = -1;
  while (previous != ids.length) {
    previous = ids.length;
    ids.addAll(all.where((f) => ids.contains(f.parentId)).map((f) => f.id));
  }
  final semua = group == null ? all : all.where((f) => ids.contains(f.id)).toList();
  final berisi = semua.where((f) => (f.materiCount ?? 0) > 0).toList();
  final dipakai = berisi.isEmpty ? semua : berisi;
  return dipakai
    ..sort((a, b) => (b.materiCount ?? 0).compareTo(a.materiCount ?? 0));
});

/// Pencarian dijalankan di server berdasarkan filter halaman yang meminta.
final _materiListProvider =
    FutureProvider.autoDispose.family<Paginated<Materi>, _MateriQuery>((
  ref,
  query,
) async {
  ref.watch(authControllerProvider.select((a) => a.session));
  final result = await ref.watch(materiRepositoryProvider).list(
        page: query.page,
        perPage: 50,
        search: query.search,
        folderId: query.folderId,
        group: query.group,
      );
  if (!result.ok || result.data == null) {
    throw Exception(result.error ?? 'Gagal memuat materi');
  }
  return result.data!;
});

final materiDetailProvider =
    FutureProvider.autoDispose.family<Materi, int>((ref, id) async {
  ref.watch(authControllerProvider.select((a) => a.session));
  final result = await ref.watch(materiRepositoryProvider).detail(id);
  if (!result.ok || result.data?.id != id) {
    throw Exception(result.error ?? 'Gagal memuat materi');
  }
  return result.data!;
});

class MateriScreen extends ConsumerStatefulWidget {
  const MateriScreen({super.key, this.group});

  final String? group;

  @override
  ConsumerState<MateriScreen> createState() => _MateriScreenState();
}

class _MateriScreenState extends ConsumerState<MateriScreen> {
  final _cari = TextEditingController();
  Timer? _debounce;
  String _search = '';
  int? _folderId;
  int _page = 1;

  _MateriQuery get _query => (
    group: widget.group,
    page: _page,
    search: _search,
    folderId: _folderId,
  );

  @override
  void dispose() {
    _debounce?.cancel();
    _cari.dispose();
    super.dispose();
  }

  void _selectFolder(int? id) {
    FocusScope.of(context).unfocus();
    _debounce?.cancel();
    if (_folderId != id) unawaited(PkgMotion.haptic(context));
    setState(() {
      _page = 1;
      _search = _cari.text.trim();
      _folderId = id;
    });
  }

  /// Tunda 400 ms supaya tiap ketikan tidak memanggil API.
  void _onCariChanged(String value) {
    _debounce?.cancel();
    // Perbarui tombol bersihkan segera; tunda hanya pencarian server.
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() {
        _page = 1;
        _search = value.trim();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(_materiListProvider(_query));
    final folders = ref.watch(materiFoldersProvider(widget.group));
    final theme = Theme.of(context);

    return Column(
      children: [
        if (widget.group != null)
          Wrap(alignment: WrapAlignment.center, children: [
            TextButton.icon(
              icon: const Icon(Icons.library_books_outlined),
              label: const Text('Semua materi'),
              onPressed: () => context.push('/materi'),
            ),
            if (NavigationPolicy(ref.watch(authControllerProvider)).isAdmin)
              TextButton.icon(
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Kelola materi'),
            onPressed: () async {
              await Navigator.of(context).push(pkgRoute<void>(context, builder: (_) => AdminMateriScreen(group: widget.group!)));
              if (mounted) {
                ref.invalidate(materiFoldersProvider(widget.group));
                ref.invalidate(_materiListProvider(_query));
              }
            },
              ),
          ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _cari,
            onChanged: _onCariChanged,
            onSubmitted: (_) => _selectFolder(_folderId),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Cari judul atau deskripsi materi',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _cari.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Bersihkan',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _cari.clear();
                        _debounce?.cancel();
                        setState(() {
                          _page = 1;
                          _search = '';
                        });
                      },
                    ),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        folders.maybeWhen(
          data: (items) => items.isEmpty
              ? const SizedBox.shrink()
              : SizedBox(
                  height: 48 + MediaQuery.textScalerOf(context).scale(16),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6, top: 8),
                        child: ChoiceChip(
                          avatar: const Icon(Icons.folder_copy_outlined),
                          showCheckmark: false,
                          label: const Text('Semua folder'),
                          selected: _folderId == null,
                          onSelected: (_) => _selectFolder(null),
                        ),
                      ),
                      ...items.map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(right: 6, top: 8),
                          child: ChoiceChip(
                            avatar: Icon(_folderId == f.id ? Icons.folder_open : Icons.folder_outlined),
                            showCheckmark: false,
                            label: Text(
                              f.materiCount == null
                                  ? f.name
                                  : '${f.name} (${f.materiCount})',
                            ),
                            selected: _folderId == f.id,
                            onSelected: (_) => _selectFolder(f.id),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          error: (_, _) => TextButton.icon(
            onPressed: () => ref.invalidate(materiFoldersProvider(widget.group)),
            icon: const Icon(Icons.refresh), label: const Text('Muat ulang folder')),
          orElse: () => const LinearProgressIndicator(),
        ),
        Expanded(
          child: PkgRefresh(
            onRefresh: () async {
              ref.invalidate(materiFoldersProvider(widget.group));
              final provider = _materiListProvider(_query);
              ref.invalidate(provider);
              try { await ref.read(provider.future); } catch (_) { /* ErrorPanel */ }
            },
            child: list.when(
              loading: () => const PkgLoadingRows(label: 'Memuat materi'),
              error: (e, _) => ErrorPanel(
                message: '$e'.replaceFirst('Exception: ', ''),
                onRetry: () => ref.invalidate(_materiListProvider(_query)),
              ),
              data: (page) {
                if (page.items.isEmpty && _page > 1) {
                  return Center(child: TextButton(
                    onPressed: () => setState(() => _page = 1),
                    child: const Text('Kembali ke halaman pertama'),
                  ));
                }
                if (page.items.isEmpty) {
                  return ErrorPanel(
                    message: _search.isEmpty && _folderId == null
                        ? 'Belum ada materi yang dipublikasikan.'
                        : 'Tidak ada materi yang cocok dengan filter ini.',
                  );
                }
                return ListView.builder(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  itemCount: page.items.length + 1,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return PkgStagger(index: 0, id: ('materials', widget.group),
                        child: Card(
                          color: theme.colorScheme.primaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                if (_page > 1)
                                  IconButton(
                                    tooltip: 'Halaman sebelumnya',
                                    onPressed: () => setState(() => _page--),
                                    icon: const Icon(Icons.chevron_left),
                                  )
                                else
                                  const Icon(Icons.menu_book_outlined),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: PkgRollingNumber(
                                    page.meta.total, format: (n) => '$n materi tersedia.',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                                if (_page < page.meta.lastPage)
                                  IconButton(
                                    tooltip: 'Halaman berikutnya',
                                    onPressed: () => setState(() => _page++),
                                    icon: const Icon(Icons.chevron_right),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }

                    final m = page.items[i - 1];
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      key: ValueKey(m.id),
                      child: PkgStagger(index: i - 1, id: ('material', m.id),
                        child: PkgPress(child: PkgHeroLink(tag: ('material', m.id),
                          child: Card(
                            margin: EdgeInsets.zero,
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(onTap: () => context.push('/materi/${m.id}'), child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          m.judul,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                  fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      const Icon(Icons.chevron_right, size: 20),
                                    ],
                                  ),
                                  if (m.deskripsi != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      m.deskripsi!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (m.folder != null)
                                        _Tag(
                                          icon: Icons.folder_outlined,
                                          label: m.folder!.name,
                                        ),
                                      if (m.pdfCount > 0)
                                        _Tag(
                                          icon: Icons.picture_as_pdf_outlined,
                                          label: '${m.pdfCount} PDF',
                                        ),
                                      if (m.videoCount > 0)
                                        _Tag(
                                          icon: Icons.play_circle_outline,
                                          label: '${m.videoCount} video',
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            )),
                          ),
                        )),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onSecondaryContainer),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: scheme.onSecondaryContainer),
          ),
        ],
      ),
    );
  }
}
