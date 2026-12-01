import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_spacing.dart';
import '../providers/restaurant_report_providers.dart';
import '../theme/report_colors.dart';

/// Carte « Chiffre d'affaires par catégorie » (commandes clôturées).
class CategoryRevenueCard extends ConsumerWidget {
  const CategoryRevenueCard({super.key});

  static final _amountFormat = NumberFormat('#,##0', 'fr');
  static final _percentFormat = NumberFormat('#0.0', 'fr');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(categoryRevenueProvider);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      decoration: BoxDecoration(
        color: ReportColors.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ReportColors.border),
        boxShadow: [
          BoxShadow(
            color: ReportColors.textPrimary.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            "Chiffre d'affaires par catégorie",
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ReportColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Montants encaissés par catégorie de produits',
            style: TextStyle(fontSize: 13, color: ReportColors.textMuted),
          ),
          const SizedBox(height: AppSpacing.sm),
          itemsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => const Text(
              'Impossible de charger le chiffre d’affaires.',
              style: TextStyle(color: ReportColors.textMuted),
            ),
            data: (items) {
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'Aucune vente sur la période.',
                      style: TextStyle(color: ReportColors.textMuted),
                    ),
                  ),
                );
              }
              final max = items.first.amount;
              return Column(
                children: [
                  for (final item in items) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: ReportColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${_amountFormat.format(item.amount)} CDF',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ReportColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 48,
                          child: Text(
                            '${_percentFormat.format(item.percentage)}%',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              color: ReportColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: max == 0 ? 0 : item.amount / max,
                        minHeight: 6,
                        color: ReportColors.kpiRevenue,
                        backgroundColor: const Color(0xFFF0F1F5),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
