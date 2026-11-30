import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/sync/auto_sync_coordinator.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../data/repositories/caisse_repository_impl.dart';
import '../../domain/entities/caisse_session_entity.dart';
import '../../domain/repositories/caisse_repository.dart';

final caisseRepositoryProvider = Provider<CaisseRepository>((ref) {
  return CaisseRepositoryImpl(database: ref.watch(databaseProvider));
});

final caisseSessionsProvider = StreamProvider<List<CaisseSessionEntity>>((ref) {
  final establishmentId = ref.watch(currentEstablishmentIdProvider);
  if (establishmentId == null) return Stream.value(const []);
  return ref
      .watch(caisseRepositoryProvider)
      .watchSessions(establishmentId: establishmentId);
});

final currentCaisseSessionProvider = StreamProvider<CaisseSessionEntity?>((
  ref,
) {
  final establishmentId = ref.watch(currentEstablishmentIdProvider);
  if (establishmentId == null) return Stream.value(null);
  return ref
      .watch(caisseRepositoryProvider)
      .watchCurrentSession(establishmentId: establishmentId);
});

final currentCaisseSummaryProvider = StreamProvider<CaisseSessionSummary>((
  ref,
) {
  final establishmentId = ref.watch(currentEstablishmentIdProvider);
  if (establishmentId == null) return Stream.value(CaisseSessionSummary.empty);
  return ref
      .watch(caisseRepositoryProvider)
      .watchCurrentSummary(establishmentId: establishmentId);
});

final caisseControllerProvider = AsyncNotifierProvider<CaisseController, void>(
  CaisseController.new,
);

class CaisseController extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  /// Clôture l'activité en cours (gérant / propriétaire uniquement).
  Future<CaisseSessionEntity?> closeCurrentSession({
    required double declaredAmount,
    String? note,
  }) async {
    final establishmentId = ref.read(currentEstablishmentIdProvider);
    CaisseSessionEntity? closed;

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      if (establishmentId == null) {
        throw StateError('Établissement introuvable.');
      }
      if (!ref.read(canManageCaisseProvider)) {
        throw StateError('Seul un gérant peut clôturer la caisse.');
      }
      closed = await ref
          .read(caisseRepositoryProvider)
          .closeCurrentSession(
            establishmentId: establishmentId,
            declaredAmount: declaredAmount,
            note: note,
            closedByMemberId: ref.read(currentMemberIdProvider),
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
    return closed;
  }
}
