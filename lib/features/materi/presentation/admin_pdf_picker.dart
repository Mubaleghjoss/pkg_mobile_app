import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';

import 'pdf_options_stub.dart' if (dart.library.js_interop) 'pdf_options_web.dart';

const adminPdfLimit = 10 * 1024 * 1024;

Future<MultipartFile?> pickAdminPdf() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom, allowedExtensions: ['pdf'], webOptions: pdfOptions,
  );
  if (file == null) return null;
  if (file.extension?.toLowerCase() != 'pdf') throw Exception('Pilih berkas PDF.');
  final size = await file.length();
  return MultipartFile.fromBytes(
    await readAdminPdf(file.readAsByteStream(), size ?? 0),
    filename: file.name, contentType: DioMediaType.parse('application/pdf'),
  );
}

Future<Uint8List> readAdminPdf(Stream<List<int>> stream, int size) async {
  if (size <= 0 || size > adminPdfLimit) throw Exception('PDF harus berisi data, maksimal 10 MiB.');
  final bytes = Uint8List(size);
  var offset = 0;
  await for (final chunk in stream) {
    final end = offset + chunk.length;
    if (end > size) throw Exception('Ukuran berkas berubah.');
    bytes.setRange(offset, end, chunk);
    offset = end;
  }
  if (offset != size) throw Exception('PDF tidak terbaca lengkap.');
  return bytes;
}
