import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/materi/presentation/admin_materi_screen.dart';

void main() {
  for (final role in ['teacher', 'admin']) {
    testWidgets('Missing PPG: explicit read-only archive for $role', (tester) async {
      final requests = <RequestOptions>[];
      final dio = Dio()..interceptors.add(InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          handler.resolve(Response(
            requestOptions: request,
            statusCode: 200,
            data: {
              'data': request.path.endsWith('/folders')
                  ? [{'id': 1, 'name': 'PKG'}, {'id': 2, 'name': 'MATERI PPG'}]
                  : [{'id': 3, 'judul': 'Arsip lama', 'is_active': false}],
            },
          ));
        },
      ));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(() => _Auth(role)),
          dioProvider.overrideWithValue(dio),
        ],
        child: const MaterialApp(home: AdminMateriScreen(group: 'PPG')),
      ));
      await tester.pumpAndSettle();
      if (role != 'admin') {
        expect(requests, isEmpty);
        expect(find.text('Semua materi'), findsNothing);
        return;
      }
      expect(requests.single.path, '/admin/materi/folders');
      expect(find.text('Arsip lama'), findsNothing);
      await tester.tap(find.text('Semua materi'));
      await tester.pumpAndSettle();
      expect(requests.last.path, '/admin/materi');
      expect(requests.last.queryParameters, {'page': 1, 'per_page': 50});
      expect(find.text('Arsip lama'), findsOneWidget);
      expect(find.text('Tambah materi'), findsNothing);
      expect(find.byTooltip('Nonaktifkan'), findsNothing);
      expect(requests.every((r) => r.method == 'GET'), isTrue);
    });
  }
}

class _Auth extends AuthController {
  _Auth(this.role);
  final String role;

  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    session: AuthSession(
      actor: AuthActor.staff, role: role, token: 'test', username: 'test',
      permissions: const ['*'], expiresAt: null,
    ),
  );
}
