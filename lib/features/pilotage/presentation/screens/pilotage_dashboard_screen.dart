import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/routing/routes.dart';
import '../../../caisse/domain/entities/caisse_session_entity.dart';
import '../../../caisse/presentation/providers/caisse_providers.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../../primary_module/controllers/primary_module_providers.dart';
import '../../../produits/domain/entities/produit_entity.dart';
import '../../../reporting/domain/entities/restaurant_report_kpis.dart';
import '../../../reporting/domain/entities/revenue_evolution_point.dart';
import '../../../reporting/presentation/theme/report_colors.dart';
import '../../../shell/presentation/widgets/primary_scaffold.dart';
import '../providers/pilotage_providers.dart';

final _amountFormat = NumberFormat('#,##0', 'fr');
final _compactFormat = NumberFormat.compact(locale: 'fr');
final _percentFormat = NumberFormat('#0.0', 'fr');

String _money(num value) => '${_amountFormat.format(value)} CDF';

/// Page d'accueil du niveau Pilotage (propriétaire) : chiffre d'affaires,
/// tendance, caisse, stock et équipe en un coup d'œil.
class PilotageDashboardScreen extends ConsumerWidget {
  const PilotageDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(canAccessPilotageProvider)) {
      return const PrimaryScaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Le pilotage est réservé au propriétaire de l’établissement.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final today = ref.watch(pilotageTodayKpisProvider);
    final week = ref.watch(pilotageWeekKpisProvider);
    final pending = ref.watch(pilotagePendingEnvoisProvider);

    return PrimaryScaffold(
      body: ColoredBox(
        color: ReportColors.pageBackground,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 130),
          children: [
            const Text(
              'Pilotage',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: ReportColors.textPrimary,
              ),
            ),
            Text(
              DateFormat('EEEE d MMMM yyyy', 'fr').format(DateTime.now()),
              style: const TextStyle(color: ReportColors.textMuted),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _RevenueCard(
                    title: "CA du jour",
                    kpis: today,
                    comparison: 'vs hier',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _RevenueCard(
                    title: 'CA de la semaine',
                    kpis: week,
                    comparison: 'vs période préc.',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _TodayStatsRow(
              kpis: today.valueOrNull,
              pendingEnvois: pending,
              onPendingTap: () => context.go(Routes.dashboard),
            ),
            const SizedBox(height: 16),
            const _TrendCard(),
            const SizedBox(height: 16),
            const _CaisseCard(),
            const SizedBox(height: 16),
            const _StockCard(),
            const SizedBox(height: 16),
            const _TopAgentsCard(),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ReportColors.cardBackground,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ReportColors.border),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.title, {this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ReportColors.textPrimary,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class _RevenueCard extends StatelessWidget {
  const _RevenueCard({
    required this.title,
    required this.kpis,
    required this.comparison,
  });

  final String title;
  final AsyncValue<RestaurantReportKpis> kpis;
  final String comparison;

  @override
  Widget build(BuildContext context) {
    final value = kpis.valueOrNull;
    final change = value?.revenueChangePercent;
    final trendColor = change == null
        ? ReportColors.textMuted
        : change >= 0
        ? ReportColors.trendUp
        : ReportColors.trendDown;
    final trend = change == null
        ? '— $comparison'
        : '${change >= 0 ? '↑' : '↓'} '
              '${_percentFormat.format(change.abs())}% $comparison';

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: ReportColors.textMuted)),
          const SizedBox(height: 6),
          Text(
            value == null ? '…' : _money(value.revenue),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: ReportColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            trend,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: trendColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayStatsRow extends StatelessWidget {
  const _TodayStatsRow({
    required this.kpis,
    required this.pendingEnvois,
    required this.onPendingTap,
  });

  final RestaurantReportKpis? kpis;
  final int pendingEnvois;
  final VoidCallback onPendingTap;

  @override
  Widget build(BuildContext context) {
    Widget stat(
      String label,
      String value, {
      Color? color,
      VoidCallback? onTap,
    }) {
      return Expanded(
        child: _Card(
          onTap: onTap,
          child: Column(
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: color ?? ReportColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  color: ReportColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        stat('Commandes\ndu jour', '${kpis?.ordersCount ?? 0}'),
        const SizedBox(width: 8),
        stat('Panier\nmoyen', _compactFormat.format(kpis?.averageBasket ?? 0)),
        const SizedBox(width: 8),
        stat('Clients\nservis', '${kpis?.clientsServed ?? 0}'),
        const SizedBox(width: 8),
        stat(
          'Envois à\nvalider',
          '$pendingEnvois',
          color: pendingEnvois > 0 ? const Color(0xFFFF8A00) : null,
          onTap: pendingEnvois > 0 ? onPendingTap : null,
        ),
      ],
    );
  }
}

class _TrendCard extends ConsumerWidget {
  const _TrendCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(pilotageTrendDaysProvider);
    final points = ref.watch(pilotageTrendProvider).valueOrNull ?? const [];

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTitle(
            'Tendance du chiffre d’affaires',
            trailing: SegmentedButton<int>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: 7, label: Text('7 j')),
                ButtonSegment(value: 30, label: Text('30 j')),
              ],
              selected: {days},
              onSelectionChanged: (selection) =>
                  ref.read(pilotageTrendDaysProvider.notifier).state =
                      selection.first,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(height: 180, child: _TrendChart(points: points)),
        ],
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  const _TrendChart({required this.points});

  final List<RevenueEvolutionPoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const Center(
        child: Text(
          'Aucune donnée.',
          style: TextStyle(color: ReportColors.textMuted),
        ),
      );
    }
    final maxY = points.fold<double>(
      0,
      (m, p) => p.revenue > m ? p.revenue : m,
    );
    final labelEvery = points.length > 10 ? 7 : 1;
    final dayFormat = DateFormat('d/M', 'fr');

    return LineChart(
      LineChartData(
        minY: 0,
        maxY: maxY == 0 ? 1 : maxY * 1.15,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => [
              for (final spot in spots)
                LineTooltipItem(
                  '${dayFormat.format(points[spot.x.toInt()].day)}\n'
                  '${_money(spot.y)}',
                  const TextStyle(color: Colors.white, fontSize: 11),
                ),
            ],
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (value, meta) => Text(
                _compactFormat.format(value),
                style: const TextStyle(
                  fontSize: 10,
                  color: ReportColors.textMuted,
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 ||
                    index >= points.length ||
                    index % labelEvery != 0) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    dayFormat.format(points[index].day),
                    style: const TextStyle(
                      fontSize: 10,
                      color: ReportColors.textMuted,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < points.length; i++)
                FlSpot(i.toDouble(), points[i].revenue),
            ],
            isCurved: true,
            preventCurveOverShooting: true,
            color: ReportColors.accent,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: ReportColors.accent.withValues(alpha: 0.12),
            ),
          ),
        ],
      ),
    );
  }
}

class _CaisseCard extends ConsumerWidget {
  const _CaisseCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(currentCaisseSummaryProvider).valueOrNull;
    final current = ref.watch(currentCaisseSessionProvider).valueOrNull;
    final closed = (ref.watch(caisseSessionsProvider).valueOrNull ?? const [])
        .where((s) => s.isClosed)
        .take(5)
        .toList();

    return _Card(
      onTap: () => context.push(Routes.caisse),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardTitle(
            'Caisse',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: ReportColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            current == null
                ? 'Aucun encaissement depuis la dernière clôture'
                : 'Activité n°${current.number} ouverte le '
                      '${DateFormat('dd/MM HH:mm', 'fr').format(current.openedAt)}',
            style: const TextStyle(color: ReportColors.textMuted),
          ),
          const SizedBox(height: 4),
          Text(
            _money(summary?.totalAmount ?? 0),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: ReportColors.textPrimary,
            ),
          ),
          if (closed.isNotEmpty) ...[
            const Divider(height: 22),
            const Text(
              'Dernières clôtures',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: ReportColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            for (final session in closed) _ClosureRow(session: session),
          ],
        ],
      ),
    );
  }
}

class _ClosureRow extends StatelessWidget {
  const _ClosureRow({required this.session});

  final CaisseSessionEntity session;

  @override
  Widget build(BuildContext context) {
    final ecart = session.difference ?? 0;
    final color = ecart.abs() < 0.5
        ? ReportColors.trendUp
        : ecart < 0
        ? ReportColors.trendDown
        : const Color(0xFFFB8C00);
    final ecartLabel = ecart.abs() < 0.5
        ? 'Juste'
        : '${ecart > 0 ? '+' : '−'}${_amountFormat.format(ecart.abs())}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'n°${session.number} · '
              '${session.closedAt == null ? '' : DateFormat('dd/MM HH:mm', 'fr').format(session.closedAt!)}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          Text(
            _money(session.declaredAmount ?? 0),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Text(
              ecartLabel,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StockCard extends ConsumerWidget {
  const _StockCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(pilotageStockAlertsProvider).valueOrNull ?? [];
    final catalogRoute = ref
        .watch(primaryModuleConfigProvider)
        .catalogTab
        .route;
    final outOfStock = alerts
        .where((p) => p.stockStatus == ProductStockStatus.outOfStock)
        .length;

    return _Card(
      onTap: () => context.go(catalogRoute),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardTitle(
            'Stock',
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: ReportColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          if (alerts.isEmpty)
            const Text(
              'Aucun produit en rupture ou sous le seuil d’alerte.',
              style: TextStyle(color: ReportColors.trendUp),
            )
          else ...[
            Text(
              '$outOfStock en rupture · ${alerts.length - outOfStock} en stock faible',
              style: const TextStyle(color: ReportColors.textMuted),
            ),
            const SizedBox(height: 8),
            for (final produit in alerts.take(6))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(
                      produit.stockStatus == ProductStockStatus.outOfStock
                          ? Icons.error_outline
                          : Icons.warning_amber_rounded,
                      size: 18,
                      color:
                          produit.stockStatus == ProductStockStatus.outOfStock
                          ? ReportColors.trendDown
                          : const Color(0xFFFB8C00),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        produit.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${produit.stock} / seuil ${produit.stockAlertThreshold}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: ReportColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            if (alerts.length > 6)
              Text(
                '+ ${alerts.length - 6} autre(s)',
                style: const TextStyle(color: ReportColors.textMuted),
              ),
          ],
        ],
      ),
    );
  }
}

class _TopAgentsCard extends ConsumerWidget {
  const _TopAgentsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agents = ref.watch(pilotageTopAgentsProvider).valueOrNull ?? [];
    final members = ref.watch(establishmentMembersProvider).valueOrNull ?? [];
    final names = {for (final m in members) m.uid: m.fullName};

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardTitle('Serveurs du jour'),
          const SizedBox(height: 8),
          if (agents.isEmpty)
            const Text(
              'Aucune commande aujourd’hui.',
              style: TextStyle(color: ReportColors.textMuted),
            )
          else
            for (final agent in agents.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        agent.memberId == null
                            ? 'Non assigné'
                            : names[agent.memberId] ?? 'Membre retiré',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '${agent.ordersCount} cmd',
                      style: const TextStyle(
                        fontSize: 12,
                        color: ReportColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _money(agent.revenue),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
