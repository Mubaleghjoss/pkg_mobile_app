import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcf_quran/qcf_quran.dart';

import '../data/quran_mushaf_preferences.dart';
import '../data/quran_reader_models.dart';

const _bismillah = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';
final _bundledBismillahPrefix = RegExp('^$_bismillah\\s+');

// Al-Fatihah's basmalah is ayah 1; At-Taubah has no opening basmalah.
bool _showsBismillahHeader(int surahNumber, int start) =>
    start == 1 && surahNumber != 1 && surahNumber != 9;

/// Moves only a duplicated opening basmalah out of the Mushaf verse flow.
String stripLeadingBismillah(int surahNumber, int ayahNumber, String text) {
  if (!_showsBismillahHeader(surahNumber, ayahNumber)) return text;
  final trimmed = text.trimLeft();
  final prefix = _bundledBismillahPrefix.matchAsPrefix(trimmed);
  if (prefix == null || prefix.end == trimmed.length) return text;
  return trimmed.substring(prefix.end);
}

class AyahEndBadge extends StatelessWidget {
  const AyahEndBadge({
    required this.number,
    required this.color,
    required this.textColor,
    required this.fontSize,
    required this.fontFamily,
    super.key,
  });

  final int number;
  final Color color;
  final Color textColor;
  final double fontSize;
  final String? fontFamily;

  @override
  Widget build(BuildContext context) {
    final badgeSize = (fontSize * 1.05).clamp(24.0, 38.0);
    final digits = convertToArabicNumber('$number');
    final digitFontSize = digits.length >= 3
        ? badgeSize * 0.34
        : digits.length == 2
        ? badgeSize * 0.40
        : badgeSize * 0.46;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        width: badgeSize,
        height: badgeSize,
        child: CustomPaint(
          painter: _RosettePainter(color: color),
          child: Center(
            child: Text(
              digits,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: fontFamily,
                fontSize: digitFontSize,
                fontWeight: FontWeight.w700,
                color: textColor,
                height: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RosettePainter extends CustomPainter {
  const _RosettePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.48;
    final innerR = size.width * 0.37;
    const points = 8;

    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? outerR : innerR;
      final angle = (math.pi / points) * i - math.pi / 2;
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();

    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, strokePaint);
    canvas.drawCircle(center, size.width * 0.31, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _RosettePainter oldDelegate) =>
      oldDelegate.color != color;
}

class MushafPageCanvas extends StatelessWidget {
  const MushafPageCanvas({
    required this.pageNumber,
    required this.chapters,
    required this.settings,
    required this.paperTheme,
    super.key,
  });

  final int pageNumber;
  final List<QuranReaderChapter> chapters;
  final QuranMushafSettings settings;
  final QuranPaperTheme paperTheme;

  @override
  Widget build(BuildContext context) {
    final segments = getPageData(pageNumber);
    final fontFamily = settings.textStyle.fontFamily;
    final firstSegment = segments.first as Map;
    final firstSurah = (firstSegment['surah'] as num).toInt();
    final firstStart = (firstSegment['start'] as num).toInt();
    final juzNumber = getJuzNumber(firstSurah, firstStart);

    return Container(
      color: paperTheme.background,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                decoration: BoxDecoration(
                  color: paperTheme.background,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: paperTheme.border, width: 1.2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final raw in segments)
                      _buildSegment(raw as Map, fontFamily),
                  ],
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: paperTheme.surface,
              border: Border(top: BorderSide(color: paperTheme.border)),
            ),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.symmetric(horizontal: 20),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Juz $juzNumber',
                      style: TextStyle(
                        color: paperTheme.mutedText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      getSurahName(firstSurah),
                      style: TextStyle(
                        color: paperTheme.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Hal. $pageNumber / $totalPagesCount',
                      style: TextStyle(
                        color: paperTheme.mutedText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegment(Map segment, String? fontFamily) {
    final surahNumber = (segment['surah'] as num).toInt();
    final start = (segment['start'] as num).toInt();
    final end = (segment['end'] as num).toInt();
    final chapter = chapters[surahNumber - 1];

    final spans = <InlineSpan>[];
    for (var ayahNum = start; ayahNum <= end; ayahNum++) {
      final ayah = chapter.ayahs[ayahNum - 1];
      final cleanText = stripLeadingBismillah(
        surahNumber,
        ayahNum,
        ayah.arabic,
      );
      if (cleanText.isNotEmpty) {
        spans.add(TextSpan(text: '$cleanText '));
      }
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: AyahEndBadge(
            number: ayahNum,
            color: paperTheme.accent,
            textColor: paperTheme.text,
            fontSize: settings.fontSize,
            fontFamily: fontFamily,
          ),
        ),
      );
      spans.add(const TextSpan(text: ' '));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (start == 1) ...[
          _SurahHeaderBanner(
            surahNumber: surahNumber,
            chapter: chapter,
            paperTheme: paperTheme,
            fontFamily: fontFamily,
          ),
          if (_showsBismillahHeader(surahNumber, start))
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 12),
              child: Text(
                _bismillah,
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontSize: (settings.fontSize * 0.92).clamp(20, 34),
                  color: paperTheme.accent,
                  height: 1.8,
                ),
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text.rich(
            TextSpan(children: spans),
            textAlign: TextAlign.justify,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: settings.fontSize,
              height: settings.lineHeight,
              color: paperTheme.text,
            ),
          ),
        ),
      ],
    );
  }
}

class _SurahHeaderBanner extends StatelessWidget {
  const _SurahHeaderBanner({
    required this.surahNumber,
    required this.chapter,
    required this.paperTheme,
    required this.fontFamily,
  });

  final int surahNumber;
  final QuranReaderChapter chapter;
  final QuranPaperTheme paperTheme;
  final String? fontFamily;

  @override
  Widget build(BuildContext context) {
    final place = getPlaceOfRevelation(surahNumber) == 'Makkah'
        ? 'Makkiyah'
        : 'Madaniyah';
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: paperTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: paperTheme.accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: paperTheme.accent.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$surahNumber',
              style: TextStyle(
                color: paperTheme.accent,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  chapter.name,
                  style: TextStyle(
                    color: paperTheme.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                Text(
                  '$place · ${chapter.ayahs.length} ayat',
                  style: TextStyle(
                    color: paperTheme.mutedText,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          Text(
            chapter.arabicName,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: fontFamily,
              color: paperTheme.accent,
              fontSize: 22,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class MushafSettingsSheet extends ConsumerWidget {
  const MushafSettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(quranMushafPreferencesProvider);
    final controller = ref.read(quranMushafPreferencesProvider.notifier);
    final paperTheme = settings.effectiveTheme(Theme.of(context).brightness);
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'Tampilan Bacaan Al-Qur\'an',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: paperTheme.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: paperTheme.border),
                ),
                child: settings.textStyle.isQcf
                    ? Text(
                        'Mode Mushaf Madinah memakai tata letak tetap 15 baris per halaman.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: paperTheme.mutedText,
                          fontSize: 13,
                        ),
                      )
                    : Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(text: 'ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: AyahEndBadge(
                                number: 2,
                                color: paperTheme.accent,
                                textColor: paperTheme.text,
                                fontSize: settings.fontSize,
                                fontFamily: settings.textStyle.fontFamily,
                              ),
                            ),
                            const TextSpan(text: '  إِيَّاكَ نَعْبُدُ '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: AyahEndBadge(
                                number: 5,
                                color: paperTheme.accent,
                                textColor: paperTheme.text,
                                fontSize: settings.fontSize,
                                fontFamily: settings.textStyle.fontFamily,
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: settings.textStyle.fontFamily,
                          fontSize: settings.fontSize,
                          height: settings.lineHeight,
                          color: paperTheme.text,
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Text(
                'Gaya Teks',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              for (final option in QuranTextStyleOption.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => controller.setTextStyle(option),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: settings.textStyle == option
                            ? theme.colorScheme.primaryContainer.withValues(
                                alpha: 0.55,
                              )
                            : theme.colorScheme.surfaceContainerLow,
                        border: Border.all(
                          color: settings.textStyle == option
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            settings.textStyle == option
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            size: 20,
                            color: settings.textStyle == option
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  option.label,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  option.deskripsi,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                'Tema Kertas',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final option in QuranPaperTheme.values)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: option == QuranPaperTheme.gelap ? 0 : 8,
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => controller.setPaperTheme(option),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: option.background,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: paperTheme == option
                                    ? theme.colorScheme.primary
                                    : option.border,
                                width: paperTheme == option ? 2 : 1,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                option.label,
                                style: TextStyle(
                                  color: option.text,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (!settings.textStyle.isQcf) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Ukuran Huruf',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text('${settings.fontSize.round()} pt'),
                  ],
                ),
                Slider(
                  min: 20,
                  max: 38,
                  divisions: 9,
                  value: settings.fontSize,
                  onChanged: controller.setFontSize,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Jarak Baris',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text('${settings.lineHeight.toStringAsFixed(1)}x'),
                  ],
                ),
                Slider(
                  min: 1.7,
                  max: 2.5,
                  divisions: 8,
                  value: settings.lineHeight,
                  onChanged: controller.setLineHeight,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class MushafNavigatorSheet extends StatefulWidget {
  const MushafNavigatorSheet({
    required this.currentPage,
    required this.chapters,
    required this.bookmarkedPages,
    required this.onSelectPage,
    super.key,
  });

  final int currentPage;
  final List<QuranReaderChapter> chapters;
  final Set<int> bookmarkedPages;
  final ValueChanged<int> onSelectPage;

  @override
  State<MushafNavigatorSheet> createState() => _MushafNavigatorSheetState();
}

class _MushafNavigatorSheetState extends State<MushafNavigatorSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  late final TextEditingController _pageInput = TextEditingController(
    text: '${widget.currentPage}',
  );
  String _surahQuery = '';

  @override
  void dispose() {
    _tabs.dispose();
    _pageInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.chapters.where((c) {
      if (_surahQuery.isEmpty) return true;
      final q = _surahQuery.toLowerCase();
      return c.name.toLowerCase().contains(q) || '${c.number}' == q;
    }).toList();
    final sortedBookmarks = widget.bookmarkedPages.toList()..sort();

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.72,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                Text(
                  'Pindah Halaman',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          TabBar(
            controller: _tabs,
            tabs: const [
              Tab(text: 'Surah'),
              Tab(text: 'Juz'),
              Tab(text: 'Halaman'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Cari nama atau nomor surah...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => setState(() => _surahQuery = v.trim()),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final surah = filtered[index];
                          final page = getPageNumber(surah.number, 1);
                          return ListTile(
                            leading: CircleAvatar(
                              radius: 16,
                              child: Text(
                                '${surah.number}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            title: Text(surah.name),
                            subtitle: Text(
                              '${surah.ayahs.length} ayat · Hal. $page',
                            ),
                            trailing: Text(
                              surah.arabicName,
                              textDirection: TextDirection.rtl,
                              style: const TextStyle(fontSize: 18),
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onSelectPage(page);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
                ListView.builder(
                  itemCount: totalJuzCount,
                  itemBuilder: (context, index) {
                    final juzNum = index + 1;
                    final page = _firstPageOfJuz(juzNum);
                    final seg = getPageData(page).first as Map;
                    final surahNum = (seg['surah'] as num).toInt();
                    return ListTile(
                      leading: CircleAvatar(
                        radius: 16,
                        child: Text(
                          '$juzNum',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      title: Text('Juz $juzNum'),
                      subtitle: Text(
                        '${getSurahName(surahNum)} · Hal. $page',
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onSelectPage(page);
                      },
                    );
                  },
                ),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _pageInput,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Nomor halaman (1–604)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton(
                          onPressed: () {
                            final target = int.tryParse(
                              _pageInput.text.trim(),
                            );
                            if (target == null) return;
                            Navigator.of(context).pop();
                            widget.onSelectPage(
                              target.clamp(1, totalPagesCount),
                            );
                          },
                          child: const Text('Buka'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Halaman Ditandai',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (sortedBookmarks.isEmpty)
                      const Text(
                        'Belum ada halaman yang ditandai. Tekan ikon bookmark di kanan atas saat membaca.',
                      )
                    else
                      for (final page in sortedBookmarks)
                        ListTile(
                          leading: const Icon(Icons.bookmark),
                          title: Text('Halaman $page'),
                          subtitle: Text(
                            getSurahName(
                              ((getPageData(page).first as Map)['surah']
                                      as num)
                                  .toInt(),
                            ),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onSelectPage(page);
                          },
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  int _firstPageOfJuz(int juzNum) {
    for (var p = 1; p <= totalPagesCount; p++) {
      final first = getPageData(p).first as Map;
      final surah = (first['surah'] as num).toInt();
      final start = (first['start'] as num).toInt();
      if (getJuzNumber(surah, start) == juzNum) return p;
    }
    return 1;
  }
}
