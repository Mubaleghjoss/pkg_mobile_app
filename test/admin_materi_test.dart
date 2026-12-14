import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/materi/data/admin_materi_repository.dart';
import 'package:pkgenerus_app/features/materi/data/materi.dart';

void main() {
  test('group selection includes descendants and excludes other roots', () {
    const folders = [MateriFolder(id: 1, name: 'PKG'), MateriFolder(id: 2, name: 'A', parentId: 1), MateriFolder(id: 3, name: 'B', parentId: 2), MateriFolder(id: 4, name: 'PPG'), MateriFolder(id: 5, name: 'C', parentId: 4)];
    expect(materiGroupFolderIds(folders, 'PKG'), {1, 2, 3});
    expect(materiGroupFolderIds(folders, 'PPG'), {4, 5});
  });

  test('admin metadata update excludes attachments and uses correct route', () async {
    final dio = Dio();
    RequestOptions? captured;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      captured = options;
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'data': {'id': 7}}));
    }));
    await AdminMateriRepository(dio).saveMateri({'judul': 'Materi', 'pdfs': ['existing'], 'rpp': 'keep', 'is_active': false}, id: 7);
    expect(captured!.path, '/admin/materi/7');
    expect(captured!.method, 'PUT');
    expect(captured!.data, {'judul': 'Materi', 'is_active': false});
  });
}
