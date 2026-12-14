import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/session_store.dart';

const attendanceStatuses = {
  'hadir': 'Hadir',
  'terlambat': 'Terlambat',
  'izin': 'Izin',
  'sakit': 'Sakit',
  'alpha': 'Alpha',
  'lainnya': 'Lainnya',
};

class PencapaianPkg {
  PencapaianPkg.fromJson(Map<String, dynamic> json)
    : siswaId = json['siswa_id'] as int,
      presensi = PresensiPkg.fromJson(json['presensi'] as Map<String, dynamic>),
      karakter = CakupanKarakter.fromJson(
        json['karakter_luhur'] as Map<String, dynamic>,
      );

  final int siswaId;
  final PresensiPkg presensi;
  final CakupanKarakter karakter;
}

class PresensiPkg {
  PresensiPkg.fromJson(Map<String, dynamic> json)
    : label = json['label'] as String,
      tercatat = _count(json['total_tercatat']),
      terverifikasi = _count(json['total_terverifikasi']),
      statusTercatat = _statuses(json['status_tercatat']),
      statusTerverifikasi = _statuses(json['status_terverifikasi']) {
    if (json['cakupan'] != 'seluruh_catatan_presensi') {
      throw const FormatException('Cakupan presensi tidak dikenal.');
    }
  }

  final String label;
  final int tercatat;
  final int terverifikasi;
  final Map<String, int> statusTercatat;
  final Map<String, int> statusTerverifikasi;

  int get hadirTercatat =>
      statusTercatat['hadir']! + statusTercatat['terlambat']!;

  static Map<String, int> _statuses(Object? payload) => Map.unmodifiable({
    for (final key in attendanceStatuses.keys) key: _count((payload as Map)[key]),
  });
}

class CakupanKarakter {
  CakupanKarakter.fromJson(Map<String, dynamic> json)
    : total = _count(json['total_karakter']),
      terpetakan = _count(json['karakter_terpetakan']),
      denganBukti = _count(json['karakter_dengan_pengajuan_terverifikasi']),
      items = List.unmodifiable(
        (json['items'] as List).map(
          (row) => BuktiKarakter.fromJson(row as Map<String, dynamic>),
        ),
      );

  final int total;
  final int terpetakan;
  final int denganBukti;
  final List<BuktiKarakter> items;
}

class BuktiKarakter {
  BuktiKarakter.fromJson(Map<String, dynamic> json)
    : id = int.tryParse('${json['id']}'),
      nomor = json['nomor'] as int,
      nama = json['nama'] as String,
      kategori = json['kategori'] as String?,
      tugas = _count(json['tugas_terpetakan']),
      terverifikasi = _count(json['pengajuan_terverifikasi']),
      menunggu = _count(json['pengajuan_menunggu_verifikasi']);

  final int? id;
  final int nomor;
  final String nama;
  final String? kategori;
  final int tugas;
  final int terverifikasi;
  final int menunggu;
}

int _count(Object? value) {
  if (value is int && value >= 0) return value;
  throw const FormatException('Jumlah tidak valid.');
}

class PencapaianPkgException implements Exception {
  const PencapaianPkgException(this.message);
  final String message;
}

final pencapaianPkgProvider = FutureProvider.autoDispose
    .family<PencapaianPkg, AuthSession>((ref, session) async {
      const expired = PencapaianPkgException('Sesi berubah. Silakan coba lagi.');
      if (!session.actor.isGenerus) throw expired;
      final store = ref.watch(sessionStoreProvider);
      final dio = ref.watch(dioProvider);
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      final snapshot = await store.readSnapshot();
      if (snapshot == null || !identical(snapshot.session, session)) {
        throw expired;
      }
      final Response<dynamic> response;
      try {
        response = await dio.get<dynamic>(
          '/pencapaian-pkg',
          options: ApiClientFactory.requireSession(snapshot),
          cancelToken: cancel,
        );
      } on DioException catch (error) {
        throw PencapaianPkgException(
          ApiResponseMapper.mapError(error).error ?? 'Gagal memuat pencapaian PKG.',
        );
      }
      final mapped = ApiResponseMapper.map(response);
      if (!mapped.ok) {
        throw PencapaianPkgException(mapped.error ?? 'Gagal memuat pencapaian PKG.');
      }
      if (!snapshot.isSameSession(await store.readSnapshot())) throw expired;
      try {
        if (mapped.data?['success'] != true) throw const FormatException();
        final data = PencapaianPkg.fromJson(
          mapped.data!['data'] as Map<String, dynamic>,
        );
        if (session.userId != null && session.userId != data.siswaId) throw expired;
        return data;
      } on TypeError {
        throw const PencapaianPkgException('Format pencapaian PKG tidak valid.');
      } on FormatException {
        throw const PencapaianPkgException('Format pencapaian PKG tidak valid.');
      }
    }, retry: (_, _) => null);
