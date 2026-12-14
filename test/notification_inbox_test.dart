import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pkgenerus_app/features/notifications/inbox.dart';
import 'package:pkgenerus_app/features/notifications/notification_center.dart';

class _Api extends Fake implements NotificationApi {
  final queries = <Map?>[];
  final writes = <String>[];
  bool offline = false;
  Completer<Map>? delayed;

  @override
  Future<Map> request(String suffix, {String method = 'GET', Map<String, dynamic>? query, Map? data}) async {
    if (suffix == '/preferences') return {'data': {'muted_threads': []}};
    if (method != 'GET') {
      writes.add('$method $suffix');
      return delayed?.future ?? Future.value({'data': {'deleted': true}});
    }
    queries.add(query);
    if (offline) throw const FormatException();
    return {
      'meta': {'last_page': 2, 'unread_count': 2},
      'data': [{
        'id': query?['page'], 'title': 'Kegiatan', 'body': 'Besok',
        'category': 'announcement', 'important': true,
        'created_at': DateTime.now().toIso8601String(),
        'target': {'type': 'announcement', 'id': 9},
      }],
    };
  }
}

Future<_Api> _mount(WidgetTester tester) async {
  final api = _Api();
  await tester.pumpWidget(ProviderScope(
    overrides: [notificationApiProvider.overrideWithValue(api)],
    child: MaterialApp(theme: ThemeData.dark(), home: const InboxScreen()),
  ));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Kegiatan'));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  setUpAll(() => initializeDateFormatting('id'));

  testWidgets('swipe writes wait for undo; leaving cancels pending deletion', (tester) async {
    final api = await _mount(tester);
    expect(find.text('Hari ini'), findsOneWidget);
    expect(find.text('Baca pengumuman'), findsOneWidget);
    for (final direction in [1, -1]) {
      await tester.drag(find.text('Kegiatan'), Offset(500.0 * direction, 0));
      await tester.pumpAndSettle();
      expect(api.writes, isEmpty);
      expect(find.text('Kegiatan'), findsNothing);
      await tester.tap(find.text('Urungkan'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('Kegiatan'), findsOneWidget);
      expect(api.writes, isEmpty);
    }
    await tester.longPress(find.text('Kegiatan'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Hapus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(find.text('Urungkan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 9));
    expect(api.writes, isEmpty);
  });

  testWidgets('debounced search and combined filters carry over to page two', (tester) async {
    final api = await _mount(tester);
    await tester.ensureVisible(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' besok ');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Belum dibaca'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Muat lagi'));
    await tester.tap(find.text('Muat lagi'));
    await tester.pumpAndSettle();
    expect(api.queries.last, {'page': 2, 'per_page': 20, 'q': 'besok', 'unread': 1, 'important': 1});
  });

  test('reject overlapping writes and keep confirmed deletion on refresh failure', () async {
    final api = _Api();
    final center = NotificationCenter(api);
    await center.refresh();
    api.delayed = Completer<Map>();
    final first = center.mutate(id: 1, delete: true);
    expect(await center.mutate(), isFalse);
    api.offline = true;
    api.delayed!.complete({'data': {'deleted': true}});
    expect(await first, isTrue);
    expect(api.writes, ['DELETE /1']);
    expect(center.rows, isEmpty);
    expect(center.error, isNotNull);
    expect(center.more, isFalse);
    center.dispose();
  });
}
