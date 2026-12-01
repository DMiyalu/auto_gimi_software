/// Les 4 indicateurs de l'écran Rapports, pour choisir la répartition à
/// afficher par serveur.
enum RestaurantKpi { revenue, orders, averageBasket, clientsServed }

/// Indicateurs d'un serveur (agent) sur la période.
class AgentReportKpis {
  const AgentReportKpis({
    required this.memberId,
    required this.revenue,
    required this.ordersCount,
    required this.closedCount,
    required this.clientsServed,
  });

  /// `null` : commandes sans serveur assigné.
  final String? memberId;
  final double revenue;
  final int ordersCount;
  final int closedCount;
  final int clientsServed;

  double get averageBasket => closedCount == 0 ? 0 : revenue / closedCount;

  double valueOf(RestaurantKpi kpi) => switch (kpi) {
    RestaurantKpi.revenue => revenue,
    RestaurantKpi.orders => ordersCount.toDouble(),
    RestaurantKpi.averageBasket => averageBasket,
    RestaurantKpi.clientsServed => clientsServed.toDouble(),
  };
}
