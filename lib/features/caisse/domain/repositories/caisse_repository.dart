import '../entities/caisse_session_entity.dart';

abstract class CaisseRepository {
  /// Historique, plus récente en premier.
  Stream<List<CaisseSessionEntity>> watchSessions({
    required String establishmentId,
  });

  /// Session ouverte en cours, ou `null` si aucun encaissement depuis la
  /// dernière clôture.
  Stream<CaisseSessionEntity?> watchCurrentSession({
    required String establishmentId,
  });

  /// Situation en direct de la session ouverte (ou vide).
  Stream<CaisseSessionSummary> watchCurrentSummary({
    required String establishmentId,
  });

  /// Clôture la session ouverte : fige le montant théorique, enregistre le
  /// montant réel déclaré et l'écart, puis ouvre la session suivante.
  Future<CaisseSessionEntity> closeCurrentSession({
    required String establishmentId,
    required double declaredAmount,
    String? note,
    String? closedByMemberId,
  });
}
