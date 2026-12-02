import '../entities/commande_entity.dart';
import '../entities/commande_envoi_entity.dart';
import '../entities/ligne_commande_entity.dart';

abstract class CommandeRepository {
  /// [servedByMemberId] non nul : seulement les commandes de ce serveur
  /// (portée d'un agent).
  Stream<List<CommandeEntity>> watchCommandes({
    required String establishmentId,
    String? servedByMemberId,
  });

  Stream<CommandeEntity?> watchCommande({
    required String establishmentId,
    required String id,
  });

  Stream<List<LigneCommandeEntity>> watchLignes({
    required String establishmentId,
    required String commandeId,
  });

  Future<CommandeEntity> createCommande({
    required String establishmentId,
    String? clientId,
    String? context,
    String? servedByMemberId,
  });

  Future<void> addProduitLine({
    required String establishmentId,
    required String commandeId,
    required String produitId,
    int quantity = 1,
  });

  Future<void> removeLine({
    required String establishmentId,
    required String lineId,
  });

  Future<void> decrementLine({
    required String establishmentId,
    required String lineId,
  });

  /// Annule la commande. Si des produits validés existaient, un envoi
  /// `annulation` validé est créé (pour imprimer le bon d'annulation) et
  /// retourné ; les envois en attente sont rejetés.
  Future<CommandeEnvoiEntity?> cancelCommande({
    required String establishmentId,
    required String commandeId,
    String? actorMemberId,
  });

  Stream<List<CommandeEnvoiEntity>> watchEnvois({
    required String establishmentId,
    required String commandeId,
  });

  /// Nombre d'envois en attente de validation, par commande.
  Stream<Map<String, int>> watchPendingEnvoiCounts({
    required String establishmentId,
  });

  /// Envois en attente de validation de tout l'établissement, du plus
  /// ancien au plus récent — sert au chrono et à l'alerte du gérant.
  Stream<List<CommandeEnvoiEntity>> watchPendingEnvois({
    required String establishmentId,
  });

  /// Crée un envoi `ajout`. Avec [autoValidate] (gérant/propriétaire),
  /// l'envoi est validé et appliqué immédiatement ; sinon il reste en
  /// attente sans impacter stock ni total.
  Future<CommandeEnvoiEntity> submitEnvoi({
    required String establishmentId,
    required String commandeId,
    required List<CommandeEnvoiRequest> requests,
    String? createdByMemberId,
    required bool autoValidate,
  });

  /// Valide un envoi en attente et l'applique aux lignes de la commande.
  Future<CommandeEnvoiEntity> validateEnvoi({
    required String establishmentId,
    required String envoiId,
    String? validatedByMemberId,
  });

  Future<void> rejectEnvoi({
    required String establishmentId,
    required String envoiId,
    String? validatedByMemberId,
  });

  Future<void> markEnvoiPrinted({
    required String establishmentId,
    required String envoiId,
  });

  /// Réduit d'une unité (ou supprime avec [removeAll]) un produit validé, en
  /// traçant un envoi `modification` validé.
  Future<CommandeEnvoiEntity> reduceLine({
    required String establishmentId,
    required String lineId,
    bool removeAll = false,
    String? actorMemberId,
  });

  /// Transition en_cours → à_payer, déclenchée par l'impression de la
  /// facture. Idempotent si déjà à_payer ; échoue si clôturée ou annulée.
  Future<void> markAwaitingPayment({
    required String establishmentId,
    required String commandeId,
  });

  /// Transition (en_cours ou à_payer) → clôturée, déclenchée par
  /// l'encaissement du paiement (avec ou sans facture imprimée au
  /// préalable). Idempotent si déjà clôturée ; échoue si annulée.
  Future<void> registerPayment({
    required String establishmentId,
    required String commandeId,
    CommandePaymentMethod paymentMethod = CommandePaymentMethod.cash,
    String? actorMemberId,
  });

  Future<void> attachClient({
    required String establishmentId,
    required String commandeId,
    required String clientId,
  });

  Future<void> detachClient({
    required String establishmentId,
    required String commandeId,
  });

  Future<void> assignServedByMember({
    required String establishmentId,
    required String commandeId,
    String? memberId,
  });
}
