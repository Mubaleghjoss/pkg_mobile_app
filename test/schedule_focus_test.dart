import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/presensi/presentation/presensi_screen.dart';
import 'package:pkgenerus_app/features/siswa/presentation/siswa_screen.dart';
import 'package:pkgenerus_app/shared/widgets/message_bubble.dart';
import 'package:pkgenerus_app/shared/widgets/schedule_focus.dart';

void main() {
  for (final type in ['attendance_record', 'attendance_schedule', 'teaching_period', 'rpp']) {
    test('$type accepts only exact integer IDs and nonempty timing', () {
      final target = (type: type, id: 17);
      final data = {'type': type, 'id': 17, 'detail': ' 10:30 '};
      expect(scheduleDetail(target, {'data': data}), '10:30');
      for (final invalid in [null, [], {...data, 'id': '17'}, {...data, 'id': 17.0},
          {...data, 'id': 18}, {...data, 'type': 'material'}, {...data, 'detail': ' '}, {...data, 'detail': 12}]) {
        expect(scheduleDetail(target, {'data': invalid}), isNull);
      }
    });
  }

  test('replacement filters remove stale fields and retain false', () {
    const old = PresensiListState(tanggal: '2026-01-01', verified: true);
    final next = old.copyWith(clearFilters: true, status: 'hadir', verified: false);
    expect(next.tanggal, isNull);
    expect(next.status, 'hadir');
    expect(next.verified, isFalse);
    expect(next.copyWith(clearFilters: true).hasFilter, isFalse);
    const students = SiswaListState(status: 'active');
    final filtered = students.copyWith(clearFilters: true, schoolGrade: 'sma_10');
    expect(filtered.status, isNull);
    expect(filtered.schoolGrade, 'sma_10');
  });

  testWidgets('bubble retains text and displays local time without fake receipt', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MessageBubble(
      mine: true, sender: 'Name', time: DateTime(2026, 4, 5, 8, 6), text: 'Halo',
    ))));
    expect(find.text('Anda'), findsOneWidget);
    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('05/04/2026 • 08:06'), findsOneWidget);
    expect(find.text('Dibaca'), findsNothing);
  });
}
