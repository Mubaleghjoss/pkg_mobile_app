import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pkgenerus_app/app/navigation/navigation_hubs.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_result.dart';
import 'package:pkgenerus_app/core/network/paginated.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/materi/data/materi.dart';
import 'package:pkgenerus_app/features/materi/data/materi_repository.dart';
import 'package:pkgenerus_app/features/materi/presentation/materi_screen.dart';
import 'package:pkgenerus_app/features/materi/presentation/materi_detail_screen.dart';

void main() {
  testWidgets('Materi PKG, PPG and legacy routes keep filters independent', (
    tester,
  ) async {
    final repository = _TestMateriRepository();
    final queries = repository.queries;

    final router = GoRouter(
      initialLocation: '/belajar',
      routes: [
        GoRoute(
          path: '/belajar',
          builder: (_, _) => const Scaffold(body: LearningHub()),
        ),
        GoRoute(
          path: '/materi/:id',
          builder: (_, state) => MateriDetailScreen(id: int.parse(state.pathParameters['id']!)),
        ),
        GoRoute(
          path: '/materi',
          builder: (context, state) {
            final group = state.uri.queryParameters['group'];
            return Scaffold(
              appBar: AppBar(
                actions: [
                  if (group == 'PKG')
                    TextButton(
                      onPressed: () => context.push('/belajar'),
                      child: const Text('Buka menu Belajar'),
                    ),
                ],
              ),
              body: MateriScreen(key: ValueKey(group), group: group),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          materiRepositoryProvider.overrideWithValue(repository),
          authControllerProvider.overrideWith(_TestAuth.new),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Materi PKG'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Daftar PKG'), findsOneWidget);
    expect(queries.last.group, 'PKG');
    await tester.tap(find.text('Daftar PKG'));
    await tester.pumpAndSettle();
    expect(find.text('Detail PKG'), findsOneWidget);
    expect(tester.takeException(), isNull);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Daftar PKG'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final search = find.byType(TextField);
    await tester.enterText(search, 'akhlak');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PKG (1)'));
    await tester.pumpAndSettle();
    final pkgQuery = queries.last;
    expect(pkgQuery, (group: 'PKG', search: 'akhlak', folderId: 1));

    final listsBeforeRefresh = queries.length;
    final foldersBeforeRefresh = repository.folderRequests;
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();
    await refresh;
    expect(queries, hasLength(listsBeforeRefresh + 1));
    expect(queries.last, pkgQuery);
    expect(repository.folderRequests, foldersBeforeRefresh + 1);

    // Keep the filtered PKG route mounted while opening PPG from the hub.
    await tester.tap(find.text('Buka menu Belajar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Materi PPG'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Daftar PPG'), findsOneWidget);
    expect(find.text('PKG (1)'), findsNothing);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(queries.last, (group: 'PPG', search: '', folderId: null));

    router.pop();
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Daftar PKG'), findsOneWidget);
    expect(tester.widget<TextField>(search).controller!.text, 'akhlak');
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'PKG (1)'))
          .selected,
      isTrue,
    );

    await tester.tap(find.text('Semua materi'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Daftar legacy'), findsOneWidget);
    expect(find.text('PKG (1)'), findsOneWidget);
    expect(find.text('PPG (1)'), findsOneWidget);
    expect(queries.last, (group: null, search: '', folderId: null));
    expect(find.text('Kelola materi'), findsNothing);
    await tester.tap(find.byTooltip('Halaman berikutnya'));
    await tester.pumpAndSettle();
    expect(repository.lastPageRequested, 2);
    expect(queries.last.group, isNull);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Daftar PKG'), findsOneWidget);
  });
}

class _TestMateriRepository extends MateriRepository {
  _TestMateriRepository() : super(Dio());

  final queries = <({String? group, String? search, int? folderId})>[];
  int folderRequests = 0;
  int lastPageRequested = 0;

  @override
  Future<ApiResult<Materi>> detail(int id) async =>
      ApiResult.success(Materi(id: id, judul: 'Detail PKG'));

  @override
  Future<ApiResult<List<MateriFolder>>> folders() async {
    folderRequests++;
    return ApiResult.success([
      const MateriFolder(id: 1, name: 'PKG', materiCount: 1),
      const MateriFolder(id: 2, name: 'PPG', materiCount: 1),
    ]);
  }

  @override
  Future<ApiResult<Paginated<Materi>>> list({
    int page = 1,
    int perPage = 15,
    String? search,
    int? folderId,
    String? bulan,
    String? group,
  }) async {
    lastPageRequested = page;
    queries.add((group: group, search: search, folderId: folderId));
    return ApiResult.success(
      Paginated(
        items: [Materi(id: 1, judul: 'Daftar ${group ?? 'legacy'}')],
        meta: PageMeta(currentPage: page, lastPage: group == null ? 2 : 1, perPage: perPage, total: 1),
      ),
    );
  }
}

class _TestAuth extends AuthController {
  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated);
}
