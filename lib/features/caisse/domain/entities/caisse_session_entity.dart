import 'dart:convert';

abstract final class CaisseSessionStatus {
  static const ouverte = 'ouverte';
  static const cloturee = 'cloturee';
}

/// Une activité de caisse : de l'ouverture (premier encaissement) à la
/// clôture manuelle par le gérant.
class CaisseSessionEntity {
  const CaisseSessionEntity({
    required this.id,
    required this.number,
    required this.status,
    required this.openedAt,
    this.openedByMemberId,
    this.closedAt,
    this.closedByMemberId,
    this.theoreticalAmount,
    this.declaredAmount,
    this.difference,
    this.ordersCount,
    this.amountByPaymentMethod = const {},
    this.note,
  });

  final String id;
  final int number;
  final String status;
  final DateTime openedAt;
  final String? openedByMemberId;
  final DateTime? closedAt;
  final String? closedByMemberId;

  /// Montant calculé par l'application (commandes encaissées).
  final double? theoreticalAmount;

  /// Montant réellement encaissé, saisi par le gérant.
  final double? declaredAmount;

  /// Réel − théorique (négatif = manque en caisse).
  final double? difference;
  final int? ordersCount;

  /// Clé : valeur de `CommandePaymentMethod`.
  final Map<String, double> amountByPaymentMethod;
  final String? note;

  bool get isOpen => status == CaisseSessionStatus.ouverte;
  bool get isClosed => status == CaisseSessionStatus.cloturee;

  static Map<String, double> decodeBreakdown(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return {
        for (final entry in decoded.entries)
          if (entry.value is num)
            entry.key.toString(): (entry.value as num).toDouble(),
      };
    } catch (_) {
      return const {};
    }
  }

  static String encodeBreakdown(Map<String, double> breakdown) =>
      jsonEncode(breakdown);
}

/// Situation en direct d'une session ouverte (avant clôture).
class CaisseSessionSummary {
  const CaisseSessionSummary({
    required this.totalAmount,
    required this.ordersCount,
    required this.amountByPaymentMethod,
    required this.unsettledOrdersCount,
  });

  static const empty = CaisseSessionSummary(
    totalAmount: 0,
    ordersCount: 0,
    amountByPaymentMethod: {},
    unsettledOrdersCount: 0,
  );

  final double totalAmount;
  final int ordersCount;
  final Map<String, double> amountByPaymentMethod;

  /// Commandes en cours ou à payer : elles compteront pour l'activité
  /// suivante si la caisse est clôturée maintenant.
  final int unsettledOrdersCount;
}
