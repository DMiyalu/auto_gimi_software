import 'dart:convert';

/// Type d'un envoi (ligne commande métier).
abstract final class CommandeEnvoiType {
  static const ajout = 'ajout';
  static const modification = 'modification';
  static const annulation = 'annulation';
}

/// Statut de validation d'un envoi.
abstract final class CommandeEnvoiStatus {
  static const enAttente = 'en_attente';
  static const validee = 'validee';
  static const rejetee = 'rejetee';
}

String commandeEnvoiStatusLabel(String key) => switch (key) {
  CommandeEnvoiStatus.enAttente => 'En attente',
  CommandeEnvoiStatus.validee => 'Validée',
  CommandeEnvoiStatus.rejetee => 'Rejetée',
  _ => key,
};

String commandeEnvoiTypeLabel(String key) => switch (key) {
  CommandeEnvoiType.ajout => 'Ajout',
  CommandeEnvoiType.modification => 'Modification',
  CommandeEnvoiType.annulation => 'Annulation',
  _ => key,
};

/// Titre imprimé en tête du bon correspondant au type d'envoi.
String commandeEnvoiSlipTitle(String key) => switch (key) {
  CommandeEnvoiType.modification => 'BON DE MODIFICATION',
  CommandeEnvoiType.annulation => "BON D'ANNULATION",
  _ => 'BON DE COMMANDE',
};

/// Produit demandé dans un envoi. [quantity] est signée : négative pour une
/// réduction ou une annulation.
class CommandeEnvoiItem {
  const CommandeEnvoiItem({
    required this.produitId,
    required this.label,
    required this.quantity,
    required this.unitPrice,
  });

  final String produitId;
  final String label;
  final int quantity;
  final double unitPrice;

  double get amount => unitPrice * quantity;

  Map<String, dynamic> toJson() => {
    'produitId': produitId,
    'libelle': label,
    'quantite': quantity,
    'prixUnitaire': unitPrice,
  };

  factory CommandeEnvoiItem.fromJson(Map<String, dynamic> json) {
    return CommandeEnvoiItem(
      produitId: json['produitId'] as String? ?? '',
      label: json['libelle'] as String? ?? '',
      quantity: (json['quantite'] as num?)?.toInt() ?? 0,
      unitPrice: (json['prixUnitaire'] as num?)?.toDouble() ?? 0,
    );
  }

  static String encodeList(List<CommandeEnvoiItem> items) =>
      jsonEncode(items.map((item) => item.toJson()).toList());

  static List<CommandeEnvoiItem> decodeList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => CommandeEnvoiItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

/// Demande d'ajout d'un produit, saisie depuis l'écran commande.
class CommandeEnvoiRequest {
  const CommandeEnvoiRequest({required this.produitId, required this.quantity});

  final String produitId;
  final int quantity;
}

class CommandeEnvoiEntity {
  const CommandeEnvoiEntity({
    required this.id,
    required this.commandeId,
    required this.number,
    required this.type,
    required this.status,
    required this.items,
    this.createdByMemberId,
    this.validatedByMemberId,
    this.validatedAt,
    this.printedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String commandeId;
  final int number;
  final String type;
  final String status;
  final List<CommandeEnvoiItem> items;
  final String? createdByMemberId;
  final String? validatedByMemberId;
  final DateTime? validatedAt;
  final DateTime? printedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isPending => status == CommandeEnvoiStatus.enAttente;
  bool get isValidated => status == CommandeEnvoiStatus.validee;
  bool get isRejected => status == CommandeEnvoiStatus.rejetee;

  /// Un envoi validé dont le bon n'a pas encore pu être imprimé.
  bool get needsPrint => isValidated && printedAt == null;

  int get totalQuantity =>
      items.fold(0, (sum, item) => sum + item.quantity.abs());

  double get totalAmount => items.fold(0, (sum, item) => sum + item.amount);
}
