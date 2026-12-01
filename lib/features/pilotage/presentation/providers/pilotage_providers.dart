import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../produits/domain/entities/produit_entity.dart';
import '../../../produits/presentation/providers/produit_providers.dart';
import '../../../reporting/domain/entities/agent_report_kpis.dart';
import '../../../reporting/domain/entities/report_date_range.dart';
import '../../../reporting/domain/entities/restaurant_report_kpis.dart';
import '../../../reporting/domain/entities/revenue_evolution_point.dart';
import '../../../reporting/domain/services/restaurant_report_aggregator.dart';
import '../../../restaurant/presentation/providers/commande_providers.dart';

/// Semaine calendaire en cours : du lundi 00:00 à demain 00:00.
ReportDateRange currentWeekRange([DateTime? now]) {
  final today = ReportDateRange.today(now);
  final monday = today.start.subtract(
    Duration(days: today.start.weekday - DateTime.monday),
  );
  return ReportDateRange(
    start: monday,
    end: today.end,
    preset: ReportPeriodPreset.custom,
  );
}

/// KPIs du jour (comparés à hier).
final pilotageTodayKpisProvider = Provider<AsyncValue<RestaurantReportKpis>>((
  ref,
) {
  return ref
      .watch(commandesProvider)
      .whenData(
        (commandes) => RestaurantReportAggregator.computeKpis(
          commandes: commandes,
          range: ReportDateRange.today(),
        ),
      );
});

/// KPIs de la semaine en cours (comparés à la période précédente de même
/// durée).
final pilotageWeekKpisProvider = Provider<AsyncValue<RestaurantReportKpis>>((
  ref,
) {
  return ref
      .watch(commandesProvider)
      .whenData(
        (commandes) => RestaurantReportAggregator.computeKpis(
          commandes: commandes,
          range: currentWeekRange(),
        ),
      );
});

/// Durée de la courbe de tendance (7 ou 30 jours).
final pilotageTrendDaysProvider = StateProvider<int>((ref) => 30);

final pilotageTrendProvider = Provider<AsyncValue<List<RevenueEvolutionPoint>>>(
  (ref) {
    final days = ref.watch(pilotageTrendDaysProvider);
    final range = days == 7
        ? ReportDateRange.last7Days()
        : ReportDateRange.last30Days();
    return ref
        .watch(commandesProvider)
        .whenData(
          (commandes) => RestaurantReportAggregator.computeRevenueEvolution(
            commandes: commandes,
            range: range,
          ),
        );
  },
);

/// Serveurs du jour, triés par chiffre d'affaires.
final pilotageTopAgentsProvider = Provider<AsyncValue<List<AgentReportKpis>>>((
  ref,
) {
  return ref.watch(commandesProvider).whenData((commandes) {
    final agents = RestaurantReportAggregator.computeKpisByAgent(
      commandes: commandes,
      range: ReportDateRange.today(),
    )..sort((a, b) => b.revenue.compareTo(a.revenue));
    return agents;
  });
});

/// Produits en rupture ou sous leur seuil d'alerte, les plus critiques en
/// premier.
final pilotageStockAlertsProvider = Provider<AsyncValue<List<ProduitEntity>>>((
  ref,
) {
  return ref.watch(produitsProvider).whenData((produits) {
    final alerts =
        produits
            .where(
              (p) =>
                  p.stockStatus == ProductStockStatus.outOfStock ||
                  p.stockStatus == ProductStockStatus.low,
            )
            .toList()
          ..sort((a, b) => a.stock.compareTo(b.stock));
    return alerts;
  });
});

/// Total des envois (lignes commande) en attente de validation.
final pilotagePendingEnvoisProvider = Provider<int>((ref) {
  final counts = ref.watch(pendingEnvoiCountsProvider).valueOrNull ?? const {};
  return counts.values.fold(0, (sum, count) => sum + count);
});
