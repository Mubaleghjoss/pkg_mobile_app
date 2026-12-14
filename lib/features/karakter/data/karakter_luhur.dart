import 'dart:convert';

/// Data terstruktur untuk bagian "Cara menerapkan" karakter luhur.
class KarakterPenerapan {
  const KarakterPenerapan({
    this.benar = const <String>[],
    this.salah = const <String>[],
    this.dampakPositif = const <String>[],
    this.dampakNegatif = const <String>[],
    this.lainnya = const <String, List<String>>{},
  });

  final List<String> benar;
  final List<String> salah;
  final List<String> dampakPositif;
  final List<String> dampakNegatif;
  final Map<String, List<String>> lainnya;

  bool get isEmpty =>
      benar.isEmpty &&
      salah.isEmpty &&
      dampakPositif.isEmpty &&
      dampakNegatif.isEmpty &&
      lainnya.values.every((items) => items.isEmpty);
}

/// Model 29 Karakter Luhur.
///
/// Field diverifikasi langsung dari respons `GET /api/v1/karakter-luhur`
/// (ringkasan) dan `/karakter-luhur/{slug}` (lengkap). Endpoint ringkas TIDAK
/// mengirim `deskripsi`/`dalil_*`, jadi field tersebut nullable dan hanya
/// terisi setelah detail dimuat.
class KarakterLuhur {
  const KarakterLuhur({
    required this.id,
    required this.nomor,
    required this.slug,
    required this.nama,
    this.namaArab,
    this.kategori,
    this.ringkas,
    this.deskripsi,
    this.definisi,
    this.dalilQuran,
    this.dalilHadits,
    this.hikmah,
    this.studiKasus,
    this.studiKasusItems = const <String>[],
    this.penerapan,
    this.penerapanDetail,
    this.tipsAmal,
    this.tipsAmalItems = const <String>[],
    this.hasPenerapan = false,
  });

  final int id;

  /// Nomor urut 1..29 yang ditampilkan sebagai badge.
  final int nomor;
  final String slug;
  final String nama;
  final String? namaArab;
  final String? kategori;

  /// Kalimat pembuka singkat untuk kartu daftar.
  final String? ringkas;

  final String? deskripsi;
  final String? definisi;
  final String? dalilQuran;
  final String? dalilHadits;
  final String? hikmah;
  final String? studiKasus;
  final List<String> studiKasusItems;
  final String? penerapan;
  final KarakterPenerapan? penerapanDetail;
  final String? tipsAmal;
  final List<String> tipsAmalItems;
  final bool hasPenerapan;

  /// True bila objek ini sudah berisi detail (bukan hanya ringkasan daftar).
  bool get isDetailed =>
      deskripsi != null ||
      definisi != null ||
      dalilQuran != null ||
      hikmah != null;

  static List<String> _list(Object? raw) {
    if (raw == null) return const <String>[];
    if (raw is List) {
      return raw
          .map((e) => _str(e))
          .whereType<String>()
          .toList(growable: false);
    }
    if (raw is String) {
      final t = raw.trim();
      if (t.isEmpty) return const <String>[];
      if (t.startsWith('[') || t.startsWith('{') || t.startsWith('"')) {
        try {
          final decoded = jsonDecode(t);
          if (decoded != t) return _list(decoded);
        } catch (_) {}
      }
      // A newline may be a paragraph break, not a list delimiter.
      return <String>[t];
    }
    final text = _str(raw);
    return text == null ? const <String>[] : <String>[text];
  }

  /// Parses Dart-style map strings only when their outer structure is clear.
  /// Ambiguous or malformed content is left untouched for the text fallback.
  static Map<String, Object?>? _parseMapString(String text) {
    if (!text.startsWith('{') || !text.endsWith('}')) return null;
    final inner = text.substring(1, text.length - 1);
    final matches = RegExp(r'(?:^|,\s*)([\w]+):\s*\[').allMatches(inner).toList();
    if (matches.isEmpty || matches.first.start != 0) return null;
    final result = <String, Object?>{};
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final end = i + 1 < matches.length ? matches[i + 1].start : inner.length;
      final content = inner.substring(match.end, end).trimRight();
      final key = match.group(1)!;
      if (!content.endsWith(']') || result.containsKey(key)) return null;
      final items = content.substring(0, content.length - 1);
      // Nested or unbalanced delimiters make the apparent boundaries ambiguous.
      if (items.contains('[') || items.contains(']') ||
          items.contains('{') || items.contains('}')) {
        return null;
      }
      // Keep the list as one item: commas within unquoted values are ambiguous.
      result[key] = items.trim().isEmpty ? <String>[] : <String>[items.trim()];
    }
    return result;
  }

  static KarakterPenerapan? _parsePenerapan(Object? raw) {
    if (raw == null) return null;
    Object? value = raw;
    if (value is String) {
      final t = value.trim();
      if (t.isEmpty) return null;
      if (t.startsWith('{')) {
        try {
          value = jsonDecode(t);
        } catch (_) {
          value = _parseMapString(t);
        }
      } else {
        return null;
      }
    }
    if (value is! Map) return null;
    final parsed = KarakterPenerapan(
      benar: _list(value['benar']),
      salah: _list(value['salah']),
      dampakPositif: _list(value['dampak_positif']),
      dampakNegatif: _list(value['dampak_negatif']),
      lainnya: {
        for (final entry in value.entries)
          if (!const {'benar', 'salah', 'dampak_positif', 'dampak_negatif'}
                  .contains(entry.key) &&
              _list(entry.value).isNotEmpty)
            '${entry.key}': _list(entry.value),
      },
    );
    return parsed.isEmpty ? null : parsed;
  }

  static String? _str(Object? v) {
    if (v == null) return null;
    if (v is String) {
      final text = v.trim();
      if (text.isEmpty) return null;
      if (text.startsWith('{') || text.startsWith('[') || text.startsWith('"')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded != text) return _str(decoded);
        } catch (_) {
          // Ordinary text may start with a JSON-like character.
        }
      }
      return text;
    }
    if (v is List) {
      final items = v
          .map((e) => _str(e))
          .whereType<String>()
          .toList(growable: false);
      return items.isEmpty ? null : items.map((e) => '• $e').join('\n');
    }
    if (v is Map) {
      final parts = <String>[];
      for (final entry in v.entries) {
        final label = '${entry.key}'.replaceAll('_', ' ').trim();
        final text = _str(entry.value);
        if (text != null) {
          parts.add('$label:\n$text');
        }
      }
      return parts.isEmpty ? null : parts.join('\n\n');
    }
    final s = '$v'.trim();
    return s.isEmpty ? null : s;
  }

  factory KarakterLuhur.fromJson(Map<String, dynamic> json) {
    final studiRaw = json['studi_kasus'];
    final studiItems = _list(studiRaw);
    final penerapanRaw = json['penerapan'];
    final penerapanDetail = _parsePenerapan(penerapanRaw);
    final penerapanStr = _str(penerapanRaw);

    return KarakterLuhur(
      id: (json['id'] as num?)?.toInt() ?? 0,
      nomor: (json['nomor'] as num?)?.toInt() ?? 0,
      slug: '${json['slug'] ?? ''}',
      nama: '${json['nama'] ?? ''}',
      namaArab: _str(json['nama_arab']),
      kategori: _str(json['kategori']),
      ringkas: _str(json['ringkas']),
      deskripsi: _str(json['deskripsi']),
      definisi: _str(json['definisi']),
      dalilQuran: _str(json['dalil_quran']),
      dalilHadits: _str(json['dalil_hadits']),
      hikmah: _str(json['hikmah']),
      studiKasus: _str(studiRaw),
      studiKasusItems: studiItems,
      penerapan: penerapanStr,
      penerapanDetail: penerapanDetail,
      tipsAmal: _str(json['tips_amal']),
      tipsAmalItems: _list(json['tips_amal']),
      hasPenerapan: json['has_penerapan'] == true,
    );
  }

  /// Bagian isi yang tersedia, dipakai pembaca untuk membangun halaman
  /// berurutan. Bagian kosong dilewati supaya tidak ada halaman hampa.
  List<KarakterSection> get sections {
    final out = <KarakterSection>[];
    void add(
      String title,
      String? body,
      String icon, {
      List<String> bullets = const <String>[],
      KarakterPenerapan? detailPenerapan,
    }) {
      if (detailPenerapan != null && !detailPenerapan.isEmpty) {
        out.add(
          KarakterSection(
            title,
            body ?? '',
            icon,
            penerapan: detailPenerapan,
          ),
        );
        return;
      }
      if (bullets.isNotEmpty) {
        out.add(
          KarakterSection(
            title,
            body ?? bullets.join('\n'),
            icon,
            bullets: bullets,
          ),
        );
        return;
      }
      if (body != null) out.add(KarakterSection(title, body, icon));
    }

    add('Apa itu $nama?', definisi ?? deskripsi, 'lightbulb');
    if (definisi != null && deskripsi != null && definisi != deskripsi) {
      add('Penjelasan', deskripsi, 'menu_book');
    }
    add('Dalil Al-Quran', dalilQuran, 'quran');
    add('Dalil Hadits', dalilHadits, 'hadits');
    add('Hikmahnya', hikmah, 'favorite');
    add(
      'Contoh nyata',
      studiKasus,
      'groups',
      bullets: studiKasusItems,
    );
    add(
      'Cara menerapkan',
      penerapan,
      'checklist',
      detailPenerapan: penerapanDetail,
    );
    add(
      'Tips amal harian',
      tipsAmal,
      'tips',
      bullets: tipsAmalItems,
    );
    return out;
  }
}

/// Satu halaman bacaan di dalam materi karakter.
class KarakterSection {
  const KarakterSection(
    this.title,
    this.body,
    this.iconKey, {
    this.bullets = const <String>[],
    this.penerapan,
  });

  final String title;
  final String body;

  /// Kunci ikon; dipetakan ke `IconData` di lapisan UI supaya model tetap
  /// bebas dependensi Flutter.
  final String iconKey;
  final List<String> bullets;
  final KarakterPenerapan? penerapan;
}
