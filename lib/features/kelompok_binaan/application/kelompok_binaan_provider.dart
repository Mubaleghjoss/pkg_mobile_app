import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/navigation/navigation_policy.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_client.dart';
import '../../auth/application/auth_controller.dart';
import '../data/kelompok_binaan_repository.dart';

final kelompokBinaanRepositoryProvider = Provider.autoDispose<KelompokBinaanRepository>((ref) {
  final auth = ref.watch(authControllerProvider);
  final dio = ref.watch(dioProvider);
  final store = ref.watch(sessionStoreProvider);
  final session = auth.session;
  // Pin the repository to the session that opened the page, including dialogs.
  return KelompokBinaanRepository(dio, sessionOptions: () async {
    if (!ref.mounted || !NavigationPolicy(auth).canManageKelompokBinaan) return null;
    final snapshot = await store.readSnapshot();
    if (!ref.mounted || snapshot == null || snapshot.session.token != session?.token ||
        snapshot.session.actor != session?.actor || snapshot.session.role != session?.role ||
        !identical(ref.read(authControllerProvider).session, session)) {
      return null;
    }
    return ApiClientFactory.requireSession(snapshot);
  });
});
