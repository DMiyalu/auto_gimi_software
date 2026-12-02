import 'package:intl/intl.dart';

import '../../reporting/domain/entities/report_date_range.dart';

/// Mode de filtre par période sur l'écran principal (liste des commandes /
/// prestations).
enum ActivityPeriodKind { today, thisWeek, thisMonth, day, range }

/// Filtre par période sélectionné. Les périodes relatives (aujourd'hui,
/// semaine, mois) sont recalculées à chaque évaluation pour rester justes
/// si l'application reste ouverte après minuit.
class ActivityPeriodFilter {
  const ActivityPeriodFilter._(this.kind, [this._fixedRange]);

  const ActivityPeriodFilter.today() : this._(ActivityPeriodKind.today);
  const ActivityPeriodFilter.thisWeek() : this._(ActivityPeriodKind.thisWeek);
  const ActivityPeriodFilter.thisMonth() : this._(ActivityPeriodKind.thisMonth);

  factory ActivityPeriodFilter.day(DateTime day) => ActivityPeriodFilter._(
    ActivityPeriodKind.day,
    ReportDateRange.singleDay(day),
  );

  factory ActivityPeriodFilter.range(DateTime start, DateTime end) =>
      ActivityPeriodFilter._(
        ActivityPeriodKind.range,
        ReportDateRange.custom(start: start, end: end),
      );

  final ActivityPeriodKind kind;
  final ReportDateRange? _fixedRange;

  ReportDateRange resolve([DateTime? now]) {
    return switch (kind) {
      ActivityPeriodKind.today => ReportDateRange.today(now),
      ActivityPeriodKind.thisWeek => ReportDateRange.thisWeek(now),
      ActivityPeriodKind.thisMonth => ReportDateRange.thisMonth(now),
      ActivityPeriodKind.day || ActivityPeriodKind.range => _fixedRange!,
    };
  }

  bool contains(DateTime instant, [DateTime? now]) =>
      resolve(now).contains(instant);

  /// Libellé court affiché dans la puce de période active.
  String get label {
    switch (kind) {
      case ActivityPeriodKind.today:
        return "Aujourd'hui";
      case ActivityPeriodKind.thisWeek:
        return 'Cette semaine';
      case ActivityPeriodKind.thisMonth:
        return 'Ce mois';
      case ActivityPeriodKind.day:
        return DateFormat('EEE d MMM yyyy', 'fr').format(_fixedRange!.start);
      case ActivityPeriodKind.range:
        final r = _fixedRange!;
        final lastDay = DateTime(r.end.year, r.end.month, r.end.day - 1);
        final fmt = DateFormat('d MMM', 'fr');
        final fmtYear = DateFormat('d MMM yyyy', 'fr');
        return '${fmt.format(r.start)} – ${fmtYear.format(lastDay)}';
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ActivityPeriodFilter &&
      other.kind == kind &&
      other._fixedRange == _fixedRange;

  @override
  int get hashCode => Object.hash(kind, _fixedRange);
}
