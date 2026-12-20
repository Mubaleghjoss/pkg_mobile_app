import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/siswa/domain/siswa.dart';
import 'package:pkgenerus_app/features/siswa/presentation/siswa_detail_screen.dart';
import 'package:pkgenerus_app/features/siswa/presentation/siswa_screen.dart';

const _student = Siswa(id: 16, nama: 'Sari', nis: '2026');

class _Students extends SiswaListController {
  @override
  SiswaListState build() => const SiswaListState(items: [_student]);
}

class _Staff extends AuthController {
  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated,
    session: AuthSession(token: 'test', expiresAt: null, username: 'tester',
      role: 'teacher', permissions: ['view_students'], actor: AuthActor.staff));
}

void main() {
  testWidgets('student tap flies avatar out of shell before detail completes', (tester) async {
    final detail = Completer<Siswa>();
    final router = GoRouter(initialLocation: '/siswa', routes: [
      ShellRoute(builder: (_, _, child) => Scaffold(body: child), routes: [
        GoRoute(path: '/siswa', builder: (_, _) => const SiswaScreen()),
      ]),
      GoRoute(path: '/siswa/:id', pageBuilder: (_, state) => CustomTransitionPage<void>(
        key: state.pageKey,
        child: SiswaDetailScreen(id: int.parse(state.pathParameters['id']!)),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
      )),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      authControllerProvider.overrideWith(_Staff.new),
      siswaListControllerProvider.overrideWith(_Students.new),
      siswaDetailProvider(16).overrideWith((_) => detail.future),
    ], child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    expect(find.byType(Hero), findsOneWidget);
    await tester.tap(find.text('Sari'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('Detail Siswa'), findsOneWidget);
    // The avatar in the overlay is not a descendant of either page.
    expect(find.byWidgetPredicate((widget) => widget is Hero && widget.tag == 'siswa-avatar-16', skipOffstage: false), findsNWidgets(2));
    final route = ModalRoute.of(tester.element(find.byType(SiswaDetailScreen)))!;
    expect(route.animation!.value, inExclusiveRange(0.0, 1.0));
    expect(find.byType(CircleAvatar), findsOneWidget);
    expect(find.ancestor(of: find.byType(CircleAvatar), matching: find.byType(Hero)), findsNothing);
    detail.complete(_student);
    await tester.pumpAndSettle();
    expect(find.text('Identitas'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
