import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/materi/presentation/admin_materi_screen.dart';

class FakeAuth extends AuthController {
  FakeAuth(this.role);
  final String role;
  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated, session: AuthSession(token: 'test', expiresAt: null, username: 'test', role: role, permissions: const [], actor: AuthActor.staff));
}

void main() {
  testWidgets('delete requires confirmation and displays server rejection without removing folder', (tester) async {
    var deletes = 0;
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.method == 'DELETE') {
        deletes++;
        handler.resolve(Response(requestOptions: request, statusCode: 409, data: {'message': 'Folder masih berisi'}));
      } else if (request.path.endsWith('/folders')) {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'data': [{'id': 1, 'name': 'PKG'}, {'id': 2, 'name': 'Anak', 'parent_id': 1}]}));
      } else {
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'data': [], 'current_page': 1, 'last_page': 1}));
      }
    }));
    await tester.pumpWidget(ProviderScope(overrides: [dioProvider.overrideWithValue(dio), authControllerProvider.overrideWith(() => FakeAuth('admin'))], child: const MaterialApp(home: AdminMateriScreen(group: 'PKG'))));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hapus folder'), findsOneWidget);
    await tester.tap(find.byTooltip('Hapus folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(deletes, 0);
    await tester.tap(find.byTooltip('Hapus folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(deletes, 1);
    expect(find.textContaining('Folder masih berisi'), findsOneWidget);
    expect(find.text('Anak'), findsOneWidget);
  });

  testWidgets('non-admin cannot access admin screen', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [authControllerProvider.overrideWith(() => FakeAuth('teacher'))], child: const MaterialApp(home: AdminMateriScreen(group: 'PKG'))));
    expect(find.text('Akses khusus admin.'), findsOneWidget);
  });
}
