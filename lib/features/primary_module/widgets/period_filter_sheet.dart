import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../controllers/primary_module_providers.dart';
import '../models/activity_period_filter.dart';

/// Bouton « filtre » à côté de la barre de recherche : ouvre le choix de la
/// période. Une pastille signale qu'une période est active.
class PeriodFilterButton extends ConsumerWidget {
  const PeriodFilterButton({
    super.key,
    required this.height,
    required this.radius,
  });

  final double height;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(primaryModuleConfigProvider);
    final active = ref.watch(modulePeriodFilterProvider) != null;

    return SizedBox(
      width: height,
      height: height,
      child: Material(
        key: const Key('period_filter_button'),
        color: active ? config.primaryColor : Colors.white,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: () => showActivityPeriodSheet(context, ref),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: active ? config.primaryColor : AppColors.borderSubtle,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.tune_rounded,
                  color: active ? Colors.white : AppColors.textMuted,
                ),
                if (active)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: config.primaryColor),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Puce affichant la période active, avec une croix pour revenir à
/// « Toutes ». N'occupe aucune place quand aucune période n'est choisie.
class ActivePeriodChip extends ConsumerWidget {
  const ActivePeriodChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(modulePeriodFilterProvider);
    if (period == null) return const SizedBox.shrink();
    final config = ref.watch(primaryModuleConfigProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, AppSpacing.sm, 18, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: InputChip(
          key: const Key('active_period_chip'),
          avatar: Icon(
            Icons.calendar_today_rounded,
            size: 16,
            color: config.primaryColor,
          ),
          label: Text(
            period.label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          onPressed: () => showActivityPeriodSheet(context, ref),
          onDeleted: () =>
              ref.read(modulePeriodFilterProvider.notifier).state = null,
          deleteButtonTooltipMessage: 'Toutes les périodes',
          backgroundColor: config.primaryColor.withValues(alpha: 0.08),
          side: BorderSide(color: config.primaryColor.withValues(alpha: 0.3)),
          shape: const StadiumBorder(),
        ),
      ),
    );
  }
}

/// Feuille de choix de la période : Toutes, Aujourd'hui, Cette semaine,
/// Ce mois, une date précise ou une plage de dates.
Future<void> showActivityPeriodSheet(BuildContext context, WidgetRef ref) {
  final current = ref.read(modulePeriodFilterProvider);
  final accent = ref.read(primaryModuleConfigProvider).primaryColor;

  void select(ActivityPeriodFilter? value) {
    ref.read(modulePeriodFilterProvider.notifier).state = value;
  }

  Widget option({
    required BuildContext sheetContext,
    required String label,
    required IconData icon,
    required bool selected,
    required Future<void> Function() onTap,
  }) {
    return ListTile(
      leading: Icon(
        selected ? Icons.radio_button_checked : icon,
        color: selected ? accent : AppColors.textMuted,
      ),
      title: Text(
        label,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
        ),
      ),
      onTap: () async {
        Navigator.of(sheetContext).pop();
        await onTap();
      },
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final kind = current?.kind;
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, AppSpacing.sm),
                child: Text(
                  'Filtrer par période',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              option(
                sheetContext: sheetContext,
                label: 'Toutes les périodes',
                icon: Icons.all_inclusive_rounded,
                selected: current == null,
                onTap: () async => select(null),
              ),
              option(
                sheetContext: sheetContext,
                label: "Aujourd'hui",
                icon: Icons.today_outlined,
                selected: kind == ActivityPeriodKind.today,
                onTap: () async => select(const ActivityPeriodFilter.today()),
              ),
              option(
                sheetContext: sheetContext,
                label: 'Cette semaine',
                icon: Icons.view_week_outlined,
                selected: kind == ActivityPeriodKind.thisWeek,
                onTap: () async =>
                    select(const ActivityPeriodFilter.thisWeek()),
              ),
              option(
                sheetContext: sheetContext,
                label: 'Ce mois',
                icon: Icons.calendar_month_outlined,
                selected: kind == ActivityPeriodKind.thisMonth,
                onTap: () async =>
                    select(const ActivityPeriodFilter.thisMonth()),
              ),
              option(
                sheetContext: sheetContext,
                label: kind == ActivityPeriodKind.day
                    ? 'Date : ${current!.label}'
                    : 'Choisir une date…',
                icon: Icons.event_outlined,
                selected: kind == ActivityPeriodKind.day,
                onTap: () async {
                  final picked = await _pickDay(context, current, accent);
                  if (picked != null) select(ActivityPeriodFilter.day(picked));
                },
              ),
              option(
                sheetContext: sheetContext,
                label: kind == ActivityPeriodKind.range
                    ? 'Plage : ${current!.label}'
                    : 'Choisir une plage de dates…',
                icon: Icons.date_range_outlined,
                selected: kind == ActivityPeriodKind.range,
                onTap: () async {
                  final picked = await _pickRange(context, current, accent);
                  if (picked != null) {
                    select(
                      ActivityPeriodFilter.range(picked.start, picked.end),
                    );
                  }
                },
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ),
        ),
      );
    },
  );
}

Widget Function(BuildContext, Widget?) _pickerTheme(Color accent) {
  return (context, child) => Theme(
    data: Theme.of(context).copyWith(
      colorScheme: Theme.of(context).colorScheme.copyWith(primary: accent),
    ),
    child: child!,
  );
}

Future<DateTime?> _pickDay(
  BuildContext context,
  ActivityPeriodFilter? current,
  Color accent,
) {
  final now = DateTime.now();
  final initial = current?.kind == ActivityPeriodKind.day
      ? current!.resolve().start
      : now;
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2020),
    lastDate: now,
    helpText: 'Choisir une date',
    confirmText: 'Appliquer',
    cancelText: 'Annuler',
    builder: _pickerTheme(accent),
  );
}

Future<DateTimeRange?> _pickRange(
  BuildContext context,
  ActivityPeriodFilter? current,
  Color accent,
) {
  final now = DateTime.now();
  DateTimeRange? initial;
  if (current?.kind == ActivityPeriodKind.range) {
    final r = current!.resolve();
    initial = DateTimeRange(
      start: r.start,
      end: DateTime(r.end.year, r.end.month, r.end.day - 1),
    );
  }
  return showDateRangePicker(
    context: context,
    firstDate: DateTime(2020),
    lastDate: now,
    initialDateRange: initial,
    helpText: 'Choisir une plage de dates',
    saveText: 'Appliquer',
    cancelText: 'Annuler',
    builder: _pickerTheme(accent),
  );
}
