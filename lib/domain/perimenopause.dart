// Perimenopause: the last bleeding a year without a period counts from.

import 'package:collection/collection.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/period_event.dart';

/// The latest day up to [today] with any bleeding: a period's last known
/// day, or a logged day with flow, spotting included. Null with none.
DateTime? lastBleedingDay(
  List<PeriodEvent> periods,
  List<DailyLog> logs, {
  required DateTime today,
}) => [
  for (final p in periods) p.endDate ?? p.startDate,
  for (final l in logs)
    if (l.flow.isBleeding) l.date,
].where((d) => !d.isAfter(today)).maxOrNull;
