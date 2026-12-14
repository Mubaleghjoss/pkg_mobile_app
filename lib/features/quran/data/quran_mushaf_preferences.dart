import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum QuranTextStyleOption {
  naskhIndonesia(
    id: 'naskh_indonesia',
    label: 'Naskh Indonesia',
    deskripsi: 'Kasrah di bawah huruf, mudah dibaca anak',
    fontFamily: 'ScheherazadeNew',
  ),
  utsmaniModern(
    id: 'utsmani_modern',
    label: 'Utsmani Modern',
    deskripsi: 'Kaligrafi naskh klasik yang bersih',
    fontFamily: 'AmiriQuran',
  ),
  madinahQcf(
    id: 'madinah_qcf',
    label: 'Mushaf Madinah',
    deskripsi: 'Tata letak 15 baris cetakan Madinah',
    fontFamily: null,
  );

  const QuranTextStyleOption({
    required this.id,
    required this.label,
    required this.deskripsi,
    required this.fontFamily,
  });

  final String id;
  final String label;
  final String deskripsi;
  final String? fontFamily;

  bool get isQcf => this == QuranTextStyleOption.madinahQcf;

  static QuranTextStyleOption fromId(String? raw) {
    return QuranTextStyleOption.values.firstWhere(
      (item) => item.id == raw,
      orElse: () => QuranTextStyleOption.naskhIndonesia,
    );
  }
}

enum QuranPaperTheme {
  putih(
    id: 'putih',
    label: 'Putih',
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFF5F7F5),
    text: Color(0xFF1A1C1A),
    mutedText: Color(0xFF5C665E),
    accent: Color(0xFF1E6B43),
    border: Color(0xFFDCE4DD),
    isDark: false,
  ),
  krem(
    id: 'krem',
    label: 'Krem Hangat',
    background: Color(0xFFFFFBF0),
    surface: Color(0xFFF7F0DC),
    text: Color(0xFF1F1A14),
    mutedText: Color(0xFF6B5D4D),
    accent: Color(0xFF8B5A2B),
    border: Color(0xFFE6D9BD),
    isDark: false,
  ),
  gelap(
    id: 'gelap',
    label: 'Gelap',
    background: Color(0xFF151412),
    surface: Color(0xFF211E1A),
    text: Color(0xFFF3E9D6),
    mutedText: Color(0xFFB5A992),
    accent: Color(0xFFE2B96B),
    border: Color(0xFF352F27),
    isDark: true,
  );

  const QuranPaperTheme({
    required this.id,
    required this.label,
    required this.background,
    required this.surface,
    required this.text,
    required this.mutedText,
    required this.accent,
    required this.border,
    required this.isDark,
  });

  final String id;
  final String label;
  final Color background;
  final Color surface;
  final Color text;
  final Color mutedText;
  final Color accent;
  final Color border;
  final bool isDark;

  static QuranPaperTheme fromId(String? raw) {
    return QuranPaperTheme.values.firstWhere(
      (item) => item.id == raw,
      orElse: () => QuranPaperTheme.krem,
    );
  }
}

class QuranMushafSettings {
  const QuranMushafSettings({
    this.textStyle = QuranTextStyleOption.naskhIndonesia,
    this.paperTheme,
    this.fontSize = 27.0,
    this.lineHeight = 2.1,
    this.lastPage = 1,
    this.bookmarkedPages = const <int>{},
  });

  final QuranTextStyleOption textStyle;
  final QuranPaperTheme? paperTheme;
  final double fontSize;
  final double lineHeight;
  final int lastPage;
  final Set<int> bookmarkedPages;

  QuranPaperTheme effectiveTheme(Brightness platformBrightness) {
    if (paperTheme != null) return paperTheme!;
    return platformBrightness == Brightness.dark
        ? QuranPaperTheme.gelap
        : QuranPaperTheme.krem;
  }

  QuranMushafSettings copyWith({
    QuranTextStyleOption? textStyle,
    QuranPaperTheme? paperTheme,
    double? fontSize,
    double? lineHeight,
    int? lastPage,
    Set<int>? bookmarkedPages,
  }) {
    return QuranMushafSettings(
      textStyle: textStyle ?? this.textStyle,
      paperTheme: paperTheme ?? this.paperTheme,
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      lastPage: lastPage ?? this.lastPage,
      bookmarkedPages: bookmarkedPages ?? this.bookmarkedPages,
    );
  }
}

class QuranMushafPreferencesController extends Notifier<QuranMushafSettings> {
  static const _styleKey = 'quran_mushaf_style_v1';
  static const _themeKey = 'quran_mushaf_theme_v1';
  static const _fontSizeKey = 'quran_mushaf_font_size_v1';
  static const _lineHeightKey = 'quran_mushaf_line_height_v1';
  static const _lastPageKey = 'quran_mushaf_last_page_v1';
  static const _bookmarksKey = 'quran_mushaf_bookmarks_v1';

  late Future<void> _loaded;

  Future<void> get loaded => _loaded;

  @override
  QuranMushafSettings build() {
    _loaded = _load();
    return const QuranMushafSettings();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final styleRaw = prefs.getString(_styleKey);
      final themeRaw = prefs.getString(_themeKey);
      final fontSize = prefs.getDouble(_fontSizeKey);
      final lineHeight = prefs.getDouble(_lineHeightKey);
      final lastPage = prefs.getInt(_lastPageKey);
      final bookmarksRaw = prefs.getStringList(_bookmarksKey) ?? const [];
      final bookmarks = bookmarksRaw
          .map(int.tryParse)
          .whereType<int>()
          .toSet();

      state = state.copyWith(
        textStyle: styleRaw == null ? null : QuranTextStyleOption.fromId(styleRaw),
        paperTheme: themeRaw == null ? null : QuranPaperTheme.fromId(themeRaw),
        fontSize: fontSize?.clamp(20.0, 38.0),
        lineHeight: lineHeight?.clamp(1.7, 2.5),
        lastPage: lastPage?.clamp(1, 604),
        bookmarkedPages: bookmarks,
      );
    } catch (_) {
      // Gunakan nilai bawaan bila SharedPreferences belum tersedia.
    }
  }

  Future<void> setTextStyle(QuranTextStyleOption style) async {
    state = state.copyWith(textStyle: style);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_styleKey, style.id);
    } catch (_) {}
  }

  Future<void> setPaperTheme(QuranPaperTheme theme) async {
    state = state.copyWith(paperTheme: theme);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeKey, theme.id);
    } catch (_) {}
  }

  Future<void> setFontSize(double size) async {
    final clamped = size.clamp(20.0, 38.0);
    state = state.copyWith(fontSize: clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_fontSizeKey, clamped);
    } catch (_) {}
  }

  Future<void> setLineHeight(double height) async {
    final clamped = height.clamp(1.7, 2.5);
    state = state.copyWith(lineHeight: clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_lineHeightKey, clamped);
    } catch (_) {}
  }

  Future<void> setLastPage(int page) async {
    final clamped = page.clamp(1, 604);
    if (state.lastPage == clamped) return;
    state = state.copyWith(lastPage: clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastPageKey, clamped);
    } catch (_) {}
  }

  Future<void> toggleBookmark(int page) async {
    final next = Set<int>.from(state.bookmarkedPages);
    if (!next.add(page)) {
      next.remove(page);
    }
    state = state.copyWith(bookmarkedPages: next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _bookmarksKey,
        next.map((e) => '$e').toList(growable: false),
      );
    } catch (_) {}
  }
}

final quranMushafPreferencesProvider =
    NotifierProvider<QuranMushafPreferencesController, QuranMushafSettings>(
      QuranMushafPreferencesController.new,
    );
