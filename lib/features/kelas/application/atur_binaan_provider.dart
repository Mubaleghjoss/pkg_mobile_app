import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/navigation/navigation_policy.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_client.dart';
import '../../auth/application/auth_controller.dart';
import '../data/atur_binaan_repository.dart';

final aturBinaanRepositoryProvider = Provider.autoDispose<AturBinaanRepository>((ref) {
  final session = ref.watch(authControllerProvider).session;
  final dio = ref.watch(dioProvider);
  final store = ref.watch(sessionStoreProvider);

  bool isCurrentAdmin() {
    if (!ref.mounted) return false;
    final auth = ref.read(authControllerProvider);
    return identical(auth.session, session) && NavigationPolicy(auth).canManageBinaan;
  }

  return AturBinaanRepository(dio, sessionOptions: () async {
    if (!isCurrentAdmin()) return null;
    final snapshot = await store.readSnapshot();
    if (!isCurrentAdmin() ||
        snapshot == null ||
        snapshot.session.token != session?.token ||
        snapshot.session.actor != session?.actor ||
        snapshot.session.role != session?.role) {
      return null;
    }
    return ApiClientFactory.requireSession(snapshot);
  });
});
