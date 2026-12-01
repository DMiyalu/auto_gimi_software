import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../domain/entities/agent_report_kpis.dart';
import '../providers/restaurant_report_providers.dart';
import '../theme/report_colors.dart';

/// Ouvre la répartition par serveur d'un indicateur de l'écran Rapports.
Future<void> showAgentBreakdownSheet(
  BuildContext context, {
  required RestaurantKpi kpi,
  required String title,
  required Color color,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => AgentBreakdownSheet(kpi: kpi, title: title, color: color),
  );
}

class AgentBreakdownSheet extends ConsumerWidget {
  const AgentBreakdownSheet({
    super.key,
    required this.kpi,
    required this.title,
    required this.color,
  });

  final RestaurantKpi kpi;
  final String title;
  final Color color;

  static final _amountFormat = NumberFormat('#,##0', 'fr');
  static final _percentFormat = NumberFormat('#0.0', 'fr');

  String _format(double value) => switch (kpi) {
    RestaurantKpi.revenue ||
    RestaurantKpi.averageBasket => '${_amountFormat.format(value)} CDF',
    _ => value.toStringAsFixed(0),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agentsAsync = ref.watch(restaurantReportKpisByAgentProvider);
    final members = ref.watch(establishmentMembersProvider).valueOrNull ?? [];
    final names = {for (final m in members) m.uid: m.fullName};

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD5D8E2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ReportColors.textPrimary,
                ),
              ),
              const Text(
                'Répartition par serveur',
                style: TextStyle(color: ReportColors.textMuted),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: agentsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => const Text('Impossible de charger.'),
                  data: (agents) {
                    final rows =
                        agents
                            .map(
                              (a) => (
                                name: a.memberId == null
                                    ? 'Non assigné'
                                    : names[a.memberId] ?? 'Membre retiré',
                                value: a.valueOf(kpi),
                              ),
                            )
                            .where((r) => r.value > 0)
                            .toList()
                          ..sort((a, b) => b.value.compareTo(a.value));
                    if (rows.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: Text(
                            'Aucune donnée sur la période.',
                            style: TextStyle(color: ReportColors.textMuted),
                          ),
                        ),
                      );
                    }
                    final total = rows.fold<double>(0, (s, r) => s + r.value);
                    final max = rows.first.value;
                    // Le panier moyen ne s'additionne pas : barre relative au
                    // meilleur serveur, sans pourcentage.
                    final showShare = kpi != RestaurantKpi.averageBasket;

                    return ListView.separated(
                      shrinkWrap: true,
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final share = total == 0 ? 0.0 : row.value / total;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    row.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: ReportColors.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  _format(row.value),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: ReportColors.textPrimary,
                                  ),
                                ),
                                if (showShare) ...[
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 48,
                                    child: Text(
                                      '${_percentFormat.format(share * 100)}%',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        color: ReportColors.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: max == 0 ? 0 : row.value / max,
                                minHeight: 6,
                                color: color,
                                backgroundColor: const Color(0xFFF0F1F5),
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
