import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../data/master_tugas_repository.dart';

final masterTugasRepositoryProvider = Provider<MasterTugasRepository>((ref) {
  return MasterTugasRepository(ref.watch(dioProvider));
});
