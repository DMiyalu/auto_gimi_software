import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:auto_mobile_software/features/primary_module/controllers/primary_module_providers.dart';
import 'package:auto_mobile_software/features/primary_module/models/activity_item.dart';
import 'package:auto_mobile_software/features/primary_module/models/activity_period_filter.dart';
import 'package:auto_mobile_software/features/reporting/domain/entities/report_date_range.dart';

class _FixedActivityList extends ActivityListNotifier {
  _FixedActivityList(this.items);
  final List<ActivityItem> items;

  @override
  List<ActivityItem> build() => items;
}

ActivityItem _item(String id, DateTime time, String status) => ActivityItem(
  id: id,
  title: id,
  subtitle: '',
  time: time,
  statusKey: status,
  statusLabel: status,
  statusColor: Colors.grey,
  leadingIcon: Icons.receipt,
);

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  // Mercredi 2 décembre 2026, 15 h.
  final now = DateTime(2026, 12, 2, 15);

  group('ReportDateRange', () {
    test('thisWeek part du lundi', () {
      final r = ReportDateRange.thisWeek(now);
      expect(r.start, DateTime(2026, 11, 30));
      expect(r.end, DateTime(2026, 12, 3));
    });

    test('thisMonth part du 1er', () {
      final r = ReportDateRange.thisMonth(now);
      expect(r.start, DateTime(2026, 12, 1));
      expect(r.end, DateTime(2026, 12, 3));
    });

    test('singleDay couvre une journée', () {
      final r = ReportDateRange.singleDay(DateTime(2026, 11, 14, 18, 30));
      expect(r.start, DateTime(2026, 11, 14));
      expect(r.end, DateTime(2026, 11, 15));
    });
  });

  group('ActivityPeriodFilter', () {
    test('libellés', () {
      expect(const ActivityPeriodFilter.today().label, "Aujourd'hui");
      expect(
        ActivityPeriodFilter.range(
          DateTime(2026, 11, 12),
          DateTime(2026, 11, 18),
        ).label,
        '12 nov. – 18 nov. 2026',
      );
    });

    test('une plage inclut son dernier jour', () {
      final f = ActivityPeriodFilter.range(
        DateTime(2026, 11, 12),
        DateTime(2026, 11, 18),
      );
      expect(f.contains(DateTime(2026, 11, 18, 23, 59)), isTrue);
      expect(f.contains(DateTime(2026, 11, 19)), isFalse);
      expect(f.contains(DateTime(2026, 11, 11, 23, 59)), isFalse);
    });
  });

  test('période et statut se combinent dans la liste filtrée', () {
    final today = DateTime.now();
    final items = [
      _item('today-open', today, 'en_cours'),
      _item('today-closed', today, 'cloturee'),
      _item('old-open', today.subtract(const Duration(days: 40)), 'en_cours'),
    ];
    final c = ProviderContainer(
      overrides: [
        activityListProvider.overrideWith(() => _FixedActivityList(items)),
      ],
    );
    addTearDown(c.dispose);

    List<String> ids() =>
        c.read(filteredActivityListProvider).map((i) => i.id).toList();

    expect(ids(), hasLength(3));

    c.read(modulePeriodFilterProvider.notifier).state =
        const ActivityPeriodFilter.today();
    expect(ids(), ['today-open', 'today-closed']);
    expect(c.read(periodFilteredActivityListProvider), hasLength(2));

    c.read(moduleSelectedFilterProvider.notifier).state = 'en_cours';
    expect(ids(), ['today-open']);

    c.read(modulePeriodFilterProvider.notifier).state = null;
    expect(ids(), ['today-open', 'old-open']);
  });
}
