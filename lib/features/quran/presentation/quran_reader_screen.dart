import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qcf_quran/qcf_quran.dart';

import '../data/quran_mushaf_preferences.dart';
import '../data/quran_reader_models.dart';
import '../data/quran_reader_repository.dart';
import 'mushaf_widgets.dart';

final quranReaderRepositoryProvider = Provider<QuranReaderRepository>((ref) {
  return QuranReaderRepository();
});

final quranChaptersProvider = FutureProvider<List<QuranReaderChapter>>((ref) {
  return ref.watch(quranReaderRepositoryProvider).chapters();
});

final quranPositionProvider = FutureProvider<QuranReadingPosition?>((ref) {
  return ref.watch(quranReaderRepositoryProvider).position();
});

class QuranLibraryScreen extends ConsumerStatefulWidget {
  const QuranLibraryScreen({super.key});

  @override
  ConsumerState<QuranLibraryScreen> createState() => _QuranLibraryScreenState();
}

class _QuranLibraryScreenState extends ConsumerState<QuranLibraryScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final chapters = ref.watch(quranChaptersProvider);
    final mushafPrefs = ref.watch(quranMushafPreferencesProvider);
    final paperTheme = mushafPrefs.effectiveTheme(Theme.of(context).brightness);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Baca Al-Quran'),
        actions: [
          IconButton(
            tooltip: 'Pengaturan tampilan',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => const MushafSettingsSheet(),
            ),
          ),
        ],
      ),
      body: chapters.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Gagal memuat Quran: $error')),
        data: (items) {
          final filtered = items.where((chapter) {
            if (_query.isEmpty) return true;
            final q = _query.toLowerCase();
            return chapter.name.toLowerCase().contains(q) ||
                '${chapter.number}' == q;
          }).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Cari surah (contoh: Al-Kahf atau 18)...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) => setState(() => _query = value.trim()),
                ),
              ),
              if (mushafPrefs.lastPage > 1 && _query.isEmpty)
                Card(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: ListTile(
                    leading: const Icon(Icons.play_arrow_rounded),
                    title: const Text('Lanjutkan membaca'),
                    subtitle: Text(
                      'Halaman ${mushafPrefs.lastPage} · ${mushafPrefs.textStyle.label}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(
                      '/quran/mushaf',
                      extra: mushafPrefs.lastPage,
                    ),
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final chapter = filtered[index];
                    final startPage = getPageNumber(chapter.number, 1);
                    return ListTile(
                      leading: CircleAvatar(child: Text('${chapter.number}')),
                      title: Text(chapter.name),
                      subtitle: Text(
                        '${chapter.ayahs.length} ayat · Hal. $startPage',
                      ),
                      trailing: Text(
                        chapter.arabicName,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: mushafPrefs.textStyle.fontFamily ??
                              'ScheherazadeNew',
                          fontSize: 22,
                          color: paperTheme.accent,
                        ),
                      ),
                      onTap: () =>
                          context.push('/quran/mushaf', extra: startPage),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class QuranReaderScreen extends ConsumerStatefulWidget {
  const QuranReaderScreen({
    required this.surahNumber,
    this.initialAyah,
    super.key,
  });
  final int surahNumber;
  final int? initialAyah;

  @override
  ConsumerState<QuranReaderScreen> createState() => _QuranReaderScreenState();
}

class _QuranReaderScreenState extends ConsumerState<QuranReaderScreen> {
  final _keys = <int, GlobalKey>{};
  Set<String> _bookmarks = {};
  int? _currentAyah;

  @override
  void initState() {
    super.initState();
    ref.read(quranReaderRepositoryProvider).bookmarks().then((value) {
      if (mounted) setState(() => _bookmarks = value);
    });
    if (widget.initialAyah != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollTo(widget.initialAyah!),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mushafSettings = ref.watch(quranMushafPreferencesProvider);
    final paperTheme = mushafSettings.effectiveTheme(
      Theme.of(context).brightness,
    );
    final chapter = ref
        .watch(quranChaptersProvider)
        .whenData((chapters) => chapters[widget.surahNumber - 1]);
    return Scaffold(
      backgroundColor: paperTheme.background,
      appBar: AppBar(
        backgroundColor: paperTheme.surface,
        foregroundColor: paperTheme.text,
        title: Text(chapter.value?.name ?? 'Al-Quran'),
        actions: [
          if (_currentAyah != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(child: Text('Ayat $_currentAyah')),
            ),
          IconButton(
            tooltip: 'Buka tampilan Mushaf',
            icon: const Icon(Icons.auto_stories_outlined),
            onPressed: () => context.push(
              '/quran/mushaf',
              extra: getPageNumber(widget.surahNumber, _currentAyah ?? 1),
            ),
          ),
        ],
      ),
      body: chapter.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Gagal memuat Quran: $error')),
        data: (value) => ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: value.ayahs.length,
          itemBuilder: (context, index) {
            final ayah = value.ayahs[index];
            final key = '${value.number}:${ayah.number}';
            return GestureDetector(
              onTap: () => _rememberPosition(value.number, ayah.number),
              child: Card(
                key: _keys.putIfAbsent(ayah.number, GlobalKey.new),
                color: paperTheme.surface,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 15,
                            child: Text('${ayah.number}'),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: _bookmarks.contains(key)
                                ? 'Hapus bookmark'
                                : 'Bookmark',
                            icon: Icon(
                              _bookmarks.contains(key)
                                  ? Icons.bookmark
                                  : Icons.bookmark_border,
                            ),
                            onPressed: () => _toggle(value.number, ayah.number),
                          ),
                        ],
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${ayah.arabic} '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: AyahEndBadge(
                                number: ayah.number,
                                color: paperTheme.accent,
                                textColor: paperTheme.text,
                                fontSize: mushafSettings.fontSize,
                                fontFamily:
                                    mushafSettings.textStyle.fontFamily ??
                                        'ScheherazadeNew',
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.right,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: mushafSettings.textStyle.fontFamily ??
                              'ScheherazadeNew',
                          fontSize: mushafSettings.fontSize,
                          height: mushafSettings.lineHeight,
                          color: paperTheme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _toggle(int surah, int ayah) async {
    final repository = ref.read(quranReaderRepositoryProvider);
    await repository.toggleBookmark(surah, ayah);
    await repository.savePosition(
      QuranReadingPosition(surah: surah, ayah: ayah),
    );
    final bookmarks = await repository.bookmarks();
    if (!mounted) return;
    setState(() => _bookmarks = bookmarks);
    ref.invalidate(quranPositionProvider);
  }

  Future<void> _rememberPosition(int surah, int ayah) async {
    final repository = ref.read(quranReaderRepositoryProvider);
    await repository.savePosition(
      QuranReadingPosition(surah: surah, ayah: ayah),
    );
    if (!mounted) return;
    setState(() => _currentAyah = ayah);
    ref.invalidate(quranPositionProvider);
  }

  void _scrollTo(int ayah) {
    final context = _keys[ayah]?.currentContext;
    if (context != null) Scrollable.ensureVisible(context, alignment: .1);
  }
}
