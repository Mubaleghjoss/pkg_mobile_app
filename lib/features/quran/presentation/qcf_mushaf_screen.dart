import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcf_quran/qcf_quran.dart';

import '../data/quran_mushaf_preferences.dart';
import '../data/quran_reader_models.dart';
import 'mushaf_widgets.dart';
import 'quran_reader_screen.dart';

class QcfMushafScreen extends ConsumerStatefulWidget {
  const QcfMushafScreen({this.initialPage, super.key});

  final int? initialPage;

  @override
  ConsumerState<QcfMushafScreen> createState() => _QcfMushafScreenState();
}

class _QcfMushafScreenState extends ConsumerState<QcfMushafScreen> {
  late PageController _controller;
  late int _page;
  bool _pageReady = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initializePage());
  }

  Future<void> _initializePage() async {
    // Resolve the saved page before creating a PageView. An explicit page
    // from a surah, bookmark or other link always takes precedence.
    await ref.read(quranMushafPreferencesProvider.notifier).loaded;
    if (!mounted) return;
    final saved = ref.read(quranMushafPreferencesProvider).lastPage;
    setState(() {
      _page = (widget.initialPage ?? saved).clamp(1, totalPagesCount);
      _controller = PageController(initialPage: _page - 1);
      _pageReady = true;
    });
  }

  @override
  void dispose() {
    if (_pageReady) _controller.dispose();
    super.dispose();
  }

  void _onPageChanged(int page) {
    if (_page != page) {
      setState(() => _page = page);
    }
    unawaited(
      ref.read(quranMushafPreferencesProvider.notifier).setLastPage(page),
    );
  }

  void _jumpToPage(int page) {
    final target = page.clamp(1, totalPagesCount);
    setState(() => _page = target);
    if (_controller.hasClients) {
      _controller.jumpToPage(target - 1);
    } else {
      _controller.dispose();
      _controller = PageController(initialPage: target - 1);
    }
    unawaited(
      ref.read(quranMushafPreferencesProvider.notifier).setLastPage(target),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(quranMushafPreferencesProvider);
    final paperTheme = settings.effectiveTheme(Theme.of(context).brightness);
    final chaptersAsync = ref.watch(quranChaptersProvider);
    if (!_pageReady) {
      return Scaffold(
        backgroundColor: paperTheme.background,
        appBar: AppBar(
          backgroundColor: paperTheme.surface,
          foregroundColor: paperTheme.text,
          title: const Text('Al-Quran'),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final segments = getPageData(_page);
    final firstSeg = segments.first as Map;
    final currentSurah = (firstSeg['surah'] as num).toInt();
    final currentStart = (firstSeg['start'] as num).toInt();
    final currentJuz = getJuzNumber(currentSurah, currentStart);
    final isBookmarked = settings.bookmarkedPages.contains(_page);

    return Scaffold(
      backgroundColor: paperTheme.background,
      appBar: AppBar(
        backgroundColor: paperTheme.surface,
        foregroundColor: paperTheme.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 4,
        title: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            final chapters = chaptersAsync.value;
            if (chapters == null) return;
            _openNavigator(chapters, settings.bookmarkedPages);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        getSurahName(currentSurah),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: paperTheme.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: paperTheme.mutedText,
                    ),
                  ],
                ),
                Text(
                  'Juz $currentJuz · Hal. $_page / $totalPagesCount · ${settings.textStyle.label}',
                  style: TextStyle(
                    color: paperTheme.mutedText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: isBookmarked ? 'Hapus tanda halaman' : 'Tandai halaman',
            icon: Icon(
              isBookmarked ? Icons.bookmark : Icons.bookmark_border,
              color: isBookmarked ? paperTheme.accent : paperTheme.text,
            ),
            onPressed: () => ref
                .read(quranMushafPreferencesProvider.notifier)
                .toggleBookmark(_page),
          ),
          IconButton(
            tooltip: 'Pengaturan teks & tampilan',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: settings.textStyle.isQcf
          ? PageviewQuran(
              key: ValueKey('qcf_${paperTheme.id}'),
              controller: _controller,
              initialPageNumber: _page,
              onPageChanged: _onPageChanged,
              theme: QcfThemeData(
                pageBackgroundColor: paperTheme.background,
                verseTextColor: paperTheme.text,
                verseNumberColor: paperTheme.accent,
              ),
            )
          : chaptersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Gagal memuat teks Al-Qur\'an: $error',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              data: (chapters) => PageView.builder(
                key: ValueKey(
                  'mushaf_${settings.textStyle.id}_${paperTheme.id}',
                ),
                controller: _controller,
                reverse: true,
                itemCount: totalPagesCount,
                onPageChanged: (index) => _onPageChanged(index + 1),
                itemBuilder: (_, index) => MushafPageCanvas(
                  pageNumber: index + 1,
                  chapters: chapters,
                  settings: settings,
                  paperTheme: paperTheme,
                ),
              ),
            ),
    );
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const MushafSettingsSheet(),
    );
  }

  void _openNavigator(
    List<QuranReaderChapter> chapters,
    Set<int> bookmarkedPages,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MushafNavigatorSheet(
        currentPage: _page,
        chapters: chapters,
        bookmarkedPages: bookmarkedPages,
        onSelectPage: _jumpToPage,
      ),
    );
  }
}
