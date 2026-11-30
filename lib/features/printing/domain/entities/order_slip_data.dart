/// Données d'un bon (commande / modification / annulation) imprimé à la
/// validation d'un envoi, sur l'imprimante de la session gérant.
class OrderSlipData {
  const OrderSlipData({
    required this.title,
    required this.establishmentName,
    required this.reference,
    required this.envoiNumber,
    this.tableLabel,
    this.serverName,
    this.validatedByName,
    required this.date,
    required this.lines,
  });

  /// BON DE COMMANDE, BON DE MODIFICATION ou BON D'ANNULATION.
  final String title;
  final String establishmentName;
  final String reference;
  final int envoiNumber;
  final String? tableLabel;
  final String? serverName;
  final String? validatedByName;
  final DateTime date;
  final List<OrderSlipLine> lines;
}

class OrderSlipLine {
  const OrderSlipLine({required this.label, required this.quantity});

  final String label;

  /// Signée : négative pour une réduction ou une annulation.
  final int quantity;
}
