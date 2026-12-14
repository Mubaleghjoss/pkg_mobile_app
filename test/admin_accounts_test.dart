import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/admin/presentation/admin_accounts_screen.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';

class _Admin extends AuthController {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    session: AuthSession(token: 'test', expiresAt: null, username: 'test',
      role: 'admin', permissions: const [], actor: AuthActor.staff),
  );
}

void main() {
  for (final role in ['siswa', 'ortu']) {
    testWidgets('$role requires guarded capabilities and explicit confirmation', (tester) async {
      final dio = Dio();
      final writes = <RequestOptions>[];
      var guarded = false;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        if (request.method != 'GET') writes.add(request);
        final caps = {'can_rename': true, if (guarded) 'reservation_version': 1};
        handler.resolve(Response(requestOptions: request, statusCode: 200,
          data: request.path.endsWith('capabilities') ? {
            'data': {'accounts': {'pamong': caps, role: caps}},
          } : {
            'data': [{'id': 9, 'name': 'Test', 'username': '001', 'can_rename': true}],
            'meta': {'last_page': 1},
          },
        ));
      }));
      await tester.pumpWidget(ProviderScope(overrides: [
        dioProvider.overrideWithValue(dio), authControllerProvider.overrideWith(_Admin.new),
      ], child: const MaterialApp(home: AdminAccountsScreen())));
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      await tap(find.text(role));
      expect(find.byIcon(Icons.edit), findsNothing);
      guarded = true;
      await tap(find.byIcon(Icons.search));
      for (final choice in ['Batal', 'Konfirmasi']) {
        await tap(find.byIcon(Icons.edit));
        await tester.enterText(find.byType(TextField).last, '002');
        await tap(find.text('Simpan'));
        expect(writes, isEmpty);
        await tap(find.text(choice));
      }
      expect(writes.single.method, 'PATCH');
      expect(writes.single.path, '/admin/accounts/$role/9');
      expect(writes.single.data, {'username': '002', 'current_username': '001', 'confirm': true});
    });
  }
}
