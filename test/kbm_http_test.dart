import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/api_config.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/kbm/kbm_api.dart';

void main() {
  // Destructive only to a fresh disposable synthetic fixture, never staging.
  if (!const bool.fromEnvironment('KBM_DISPOSABLE_FIXTURE')) return;
  test('Laravel HTTP: forced Guru, rotation, preplan and admin linking', () async {
    expect(ApiConfig.localQa && !ApiConfig.staging, isTrue);
    expect(ApiConfig.baseUrl, 'http://127.0.0.1:8010');
    final store = MemorySessionStore();
    final container = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(store),
    ]);
    addTearDown(container.dispose);
    final controller = container.read(authControllerProvider.notifier);
    final auth = container.read(authRepositoryProvider);
    final dio = container.read(dioProvider);
    await Future<void>.delayed(Duration.zero);
    AuthSession current() => container.read(authControllerProvider).session!;
    KbmApi api() => KbmApi(dio, store, current());
    Future<void> login(String name, String role, [String password = 'Test#12345']) async {
      expect(await controller.login(username: 'qa_$name', password: password), isTrue, reason: name);
      expect(current().kbmRole, role);
      await controller.restoreSession();
      expect(identical(current(), await store.read()), isTrue);
      expect(current().kbmRole, role);
    }

    await login('smp', 'guru');
    expect(current().mustChangePassword, isTrue);
    expect(current().permissions, isEmpty);
    expect((await auth.refresh()).ok, isFalse);
    const updated = 'Next#98765';
    expect((await auth.changePassword(currentPassword: 'Test#12345', newPassword: updated)).ok, isTrue);
    expect((await auth.me()).statusCode, 401);
    expect(await store.read(), isNull);
    await login('smp', 'guru', updated);
    expect(current().mustChangePassword, isFalse);
    final old = api();
    final lesson = (await old.sessions('2027-01')).single;
    expect(lesson['teacher'], 'Guru');
    expect(lesson['targets'], isEmpty);
    expect(lesson['can_submit'], isFalse);
    final id = lesson['id'] as String;
    expect((await auth.refresh()).ok, isTrue);
    expect(identical(current(), await store.read()), isTrue);
    await expectLater(old.detail(id), throwsA(isA<KbmError>()));
    expect((await api().detail(id))['can_submit'], isFalse);
    await controller.logout();
    await login('teacher', 'teacher');
    await controller.logout();
    await login('admin', 'admin');
    final admin = api();
    expect(await admin.sessions('2027-01'), hasLength(2));
    final draft = await admin.generate({
      'semester': 2, 'start_time': '19:30',
      'excluded_dates': [for (var i = 1; i <= 181; i++) if (i != 4)
        DateTime.utc(2027, 1, i).toIso8601String().substring(0, 10)],
    });
    expect(KbmApi.complete(await admin.reopen(draft['id'])), isTrue);
    await admin.publish(draft, confirmed: true);
    expect(rows((await admin.detail(id))['targets']).first['grade'], 'smp_7');
    await controller.logout();
    await login('smp', 'guru', updated);
    final linked = await api().detail(id);
    expect(rows(linked['targets']).first['unit'], 'one');
    expect(linked['can_submit'], isTrue);
    await api().save(linked, {'notes': 'Synthetic', 'realization_status': 'sebagian', 'follow_up': 'Test'});
    expect((await api().detail(id))['journal']['follow_up'], 'Test');
    await controller.logout();
    expect(await store.read(), isNull);
  });
}
