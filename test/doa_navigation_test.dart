import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/doa/presentation/doa_screen.dart';

void main() {
  test('doa memilih tab Belajar untuk siswa', () {
    expect(NavigationPolicy(_session(AuthActor.siswa)).primaryPathFor('/doa'), '/belajar');
  });

  for (final deleteAfterEdit in [false, true]) {
    testWidgets(deleteAfterEdit ? 'hapus setelah edit mengembalikan refresh' : 'back setelah edit mengembalikan refresh', (tester) async {
      final dio = Dio();
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
          'data': {'id': 1, 'judul': 'Doa', 'arab': 'دعاء'},
        }));
      }));
      bool? result;
      await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio), authControllerProvider.overrideWith(_Admin.new)],
        child: MaterialApp(home: Builder(builder: (context) => Scaffold(body: TextButton(
          onPressed: () async { result = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const DoaDetailScreen(id: 1))); },
          child: const Text('Buka'),
        )))),
      ));
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ubah'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Simpan'), 300, scrollable: find.descendant(of: find.byType(DoaFormScreen), matching: find.byType(Scrollable)).first);
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      if (deleteAfterEdit) {
        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus').last);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.text('Buka'), findsOneWidget);
      expect(result, isTrue);
    });
  }
}

AuthState _session(AuthActor actor) => AuthState(
  status: AuthStatus.authenticated,
  session: AuthSession(token: 'test', expiresAt: null, username: 'test', role: actor == AuthActor.staff ? 'admin' : null, permissions: const [], actor: actor),
);

class _Admin extends AuthController {
  @override
  AuthState build() => _session(AuthActor.staff);
}
