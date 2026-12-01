import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/sync/auto_sync_coordinator.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../data/repositories/commande_repository_impl.dart';
import '../../domain/entities/commande_entity.dart';
import '../../domain/entities/commande_envoi_entity.dart';
import '../../domain/entities/ligne_commande_entity.dart';
import '../../domain/repositories/commande_repository.dart';

final commandeRepositoryProvider = Provider<CommandeRepository>((ref) {
  return CommandeRepositoryImpl(database: ref.watch(databaseProvider));
});

final commandesProvider = StreamProvider<List<CommandeEntity>>((ref) {
  final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
  if (establishment == null) return Stream.value(const []);
  return ref
      .watch(commandeRepositoryProvider)
      .watchCommandes(
        establishmentId: establishment.id,
        servedByMemberId: ref.watch(activityAuthorScopeProvider),
      );
});

final commandeProvider = StreamProvider.family<CommandeEntity?, String>((
  ref,
  commandeId,
) {
  final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
  if (establishment == null) return Stream.value(null);
  final authorScope = ref.watch(activityAuthorScopeProvider);
  final stream = ref
      .watch(commandeRepositoryProvider)
      .watchCommande(establishmentId: establishment.id, id: commandeId);
  if (authorScope == null) return stream;
  // Agent : une commande servie par quelqu'un d'autre reste invisible, même
  // ouverte par lien direct.
  return stream.map(
    (commande) => commande?.servedByMemberId == authorScope ? commande : null,
  );
});

final commandeLinesProvider =
    StreamProvider.family<List<LigneCommandeEntity>, String>((ref, commandeId) {
      final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
      if (establishment == null) return Stream.value(const []);
      return ref
          .watch(commandeRepositoryProvider)
          .watchLignes(
            establishmentId: establishment.id,
            commandeId: commandeId,
          );
    });

final commandeEnvoisProvider =
    StreamProvider.family<List<CommandeEnvoiEntity>, String>((ref, commandeId) {
      final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
      if (establishment == null) return Stream.value(const []);
      return ref
          .watch(commandeRepositoryProvider)
          .watchEnvois(
            establishmentId: establishment.id,
            commandeId: commandeId,
          );
    });

/// Nombre d'envois en attente de validation, par id de commande.
final pendingEnvoiCountsProvider = StreamProvider<Map<String, int>>((ref) {
  final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
  if (establishment == null) return Stream.value(const {});
  return ref
      .watch(commandeRepositoryProvider)
      .watchPendingEnvoiCounts(establishmentId: establishment.id);
});

final commandeControllerProvider =
    AsyncNotifierProvider<CommandeController, void>(CommandeController.new);

class CommandeController extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  String _requireEstablishmentId() {
    final establishment = ref.read(currentEstablishmentProvider).valueOrNull;
    if (establishment == null) {
      throw StateError('Établissement introuvable.');
    }
    return establishment.id;
  }

  void _ensureCanCreateActivities() {
    if (!ref.read(canCreateActivitiesProvider)) {
      throw StateError(
        'Vous n’avez pas le droit de gérer les activités de cet établissement.',
      );
    }
  }

  void _ensure(bool allowed, String message) {
    if (!allowed) throw StateError(message);
  }

  void _ensureCanReduceOrCancel() => _ensure(
    ref.read(canReduceOrCancelOrderProvider),
    'Seul un gérant peut réduire, retirer ou annuler des produits.',
  );

  void _ensureCanValidate() => _ensure(
    ref.read(canValidateOrderLinesProvider),
    'Seul un gérant peut valider les envois.',
  );

  String? get _memberId => ref.read(currentMemberIdProvider);

  Future<String> createCommande({String? clientId, String? context}) async {
    final establishmentId = _requireEstablishmentId();
    String? commandeId;

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanCreateActivities();
      final commande = await ref
          .read(commandeRepositoryProvider)
          .createCommande(
            establishmentId: establishmentId,
            clientId: clientId,
            context: context,
            servedByMemberId: _memberId,
          );
      commandeId = commande.id;
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });

    if (state.hasError) throw state.error!;
    return commandeId!;
  }

  /// Ajout d'un seul produit (stepper « + ») : passe par un envoi.
  Future<CommandeEnvoiEntity?> addProduitLine({
    required String commandeId,
    required String produitId,
    int quantity = 1,
  }) {
    return submitEnvoi(
      commandeId: commandeId,
      requests: [
        CommandeEnvoiRequest(produitId: produitId, quantity: quantity),
      ],
    );
  }

  /// Envoie un lot de produits. Validé automatiquement pour un gérant ou un
  /// propriétaire, en attente de validation pour un agent.
  Future<CommandeEnvoiEntity?> submitEnvoi({
    required String commandeId,
    required List<CommandeEnvoiRequest> requests,
  }) async {
    final establishmentId = _requireEstablishmentId();
    CommandeEnvoiEntity? envoi;

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanCreateActivities();
      envoi = await ref
          .read(commandeRepositoryProvider)
          .submitEnvoi(
            establishmentId: establishmentId,
            commandeId: commandeId,
            requests: requests,
            createdByMemberId: _memberId,
            autoValidate: ref.read(canValidateOrderLinesProvider),
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
    return envoi;
  }

  Future<CommandeEnvoiEntity?> validateEnvoi({required String envoiId}) async {
    final establishmentId = _requireEstablishmentId();
    CommandeEnvoiEntity? envoi;

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanValidate();
      envoi = await ref
          .read(commandeRepositoryProvider)
          .validateEnvoi(
            establishmentId: establishmentId,
            envoiId: envoiId,
            validatedByMemberId: _memberId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
    return envoi;
  }

  Future<void> rejectEnvoi({required String envoiId}) async {
    final establishmentId = _requireEstablishmentId();

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanValidate();
      await ref
          .read(commandeRepositoryProvider)
          .rejectEnvoi(
            establishmentId: establishmentId,
            envoiId: envoiId,
            validatedByMemberId: _memberId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
  }

  Future<void> markEnvoiPrinted({required String envoiId}) async {
    final establishmentId = _requireEstablishmentId();
    await ref
        .read(commandeRepositoryProvider)
        .markEnvoiPrinted(establishmentId: establishmentId, envoiId: envoiId);
    ref.read(autoSyncCoordinatorProvider).schedulePush();
  }

  Future<CommandeEnvoiEntity?> removeLine({required String lineId}) {
    return _reduceLine(lineId: lineId, removeAll: true);
  }

  Future<CommandeEnvoiEntity?> decrementLine({required String lineId}) {
    return _reduceLine(lineId: lineId, removeAll: false);
  }

  Future<CommandeEnvoiEntity?> _reduceLine({
    required String lineId,
    required bool removeAll,
  }) async {
    final establishmentId = _requireEstablishmentId();
    CommandeEnvoiEntity? envoi;

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanReduceOrCancel();
      envoi = await ref
          .read(commandeRepositoryProvider)
          .reduceLine(
            establishmentId: establishmentId,
            lineId: lineId,
            removeAll: removeAll,
            actorMemberId: _memberId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
    return envoi;
  }

  /// Annule la commande (gérant). Retourne l'envoi d'annulation à imprimer,
  /// ou `null` si la commande ne contenait aucun produit validé.
  Future<CommandeEnvoiEntity?> cancelCommande({
    required String commandeId,
  }) async {
    final establishmentId = _requireEstablishmentId();
    CommandeEnvoiEntity? envoi;

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanReduceOrCancel();
      envoi = await ref
          .read(commandeRepositoryProvider)
          .cancelCommande(
            establishmentId: establishmentId,
            commandeId: commandeId,
            actorMemberId: _memberId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
    return envoi;
  }

  /// Déclenché par l'impression réussie d'une facture : en_cours → à_payer.
  Future<void> markAwaitingPayment({required String commandeId}) async {
    final establishmentId = _requireEstablishmentId();

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanCreateActivities();
      await ref
          .read(commandeRepositoryProvider)
          .markAwaitingPayment(
            establishmentId: establishmentId,
            commandeId: commandeId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
  }

  /// Déclenché par l'encaissement du paiement : (en_cours ou à_payer) →
  /// clôturée.
  Future<void> registerPayment({
    required String commandeId,
    CommandePaymentMethod paymentMethod = CommandePaymentMethod.cash,
  }) async {
    final establishmentId = _requireEstablishmentId();

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensure(
        ref.read(canCollectPaymentProvider),
        'Seul un gérant peut encaisser une commande.',
      );
      await ref
          .read(commandeRepositoryProvider)
          .registerPayment(
            establishmentId: establishmentId,
            commandeId: commandeId,
            paymentMethod: paymentMethod,
            actorMemberId: _memberId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
  }

  Future<void> attachClient({
    required String commandeId,
    required String clientId,
  }) async {
    final establishmentId = _requireEstablishmentId();

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanCreateActivities();
      await ref
          .read(commandeRepositoryProvider)
          .attachClient(
            establishmentId: establishmentId,
            commandeId: commandeId,
            clientId: clientId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
  }

  Future<void> detachClient(String commandeId) async {
    final establishmentId = _requireEstablishmentId();

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanCreateActivities();
      await ref
          .read(commandeRepositoryProvider)
          .detachClient(
            establishmentId: establishmentId,
            commandeId: commandeId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
  }

  Future<void> assignServedByMember({
    required String commandeId,
    String? memberId,
  }) async {
    final establishmentId = _requireEstablishmentId();

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanCreateActivities();
      // Un agent ne voit que ses commandes : la réattribuer la lui ferait
      // perdre de vue. Seule la gestion change le serveur.
      _ensure(
        ref.read(activityAuthorScopeProvider) == null,
        'Seul un gérant peut changer le serveur d’une commande.',
      );
      await ref
          .read(commandeRepositoryProvider)
          .assignServedByMember(
            establishmentId: establishmentId,
            commandeId: commandeId,
            memberId: memberId,
          );
      ref.read(autoSyncCoordinatorProvider).schedulePush();
    });
  }
}
