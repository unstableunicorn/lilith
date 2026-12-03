// Perimenopause: the last bleeding a year without a period counts from,
// and what the logged cycles say about their regularity.

import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/day.dart';
import 'package:lilith/domain/life_factor.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:meta/meta.dart';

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

/// The latest day up to [today] with bleeding that came a year or more
/// after the bleeding before it, which the NHS says a GP should check.
/// Null when there is none.
DateTime? bleedingAfterYear(
  List<PeriodEvent> periods,
  List<DailyLog> logs, {
  required DateTime today,
}) {
  final days = _bleedingDays(periods, logs, today: dateOnly(today));
  return [
    for (var i = 1; i < days.length; i++)
      if (!days[i].isBefore(_yearAfter(days[i - 1]))) days[i],
  ].lastOrNull;
}

/// Whether bleeding on [day] would come a year or more after the last
/// bleeding before it; false with none before.
bool comesAYearOn(
  DateTime day,
  List<PeriodEvent> periods,
  List<DailyLog> logs,
) {
  final on = dateOnly(day);
  final before = _bleedingDays(
    periods,
    logs,
    today: addDays(on, -1),
  ).lastOrNull;
  return before != null && !on.isBefore(_yearAfter(before));
}

DateTime _yearAfter(DateTime day) => DateTime(day.year + 1, day.month, day.day);

/// Every day up to [today] with bleeding, oldest first: each day of each
/// period, and each logged day with flow.
List<DateTime> _bleedingDays(
  List<PeriodEvent> periods,
  List<DailyLog> logs, {
  required DateTime today,
}) => {
  for (final p in periods)
    for (
      var d = p.startDate;
      !d.isAfter(p.endDate ?? p.startDate);
      d = addDays(d, 1)
    )
      d,
  for (final l in logs)
    if (l.flow.isBleeding) l.date,
}.where((d) => !d.isAfter(today)).sorted(_byDay);

/// The STRAW+10 stage of the menopausal transition the cycles fit.
enum TransitionStage {
  /// Consecutive cycle lengths differ by 7 days or more, and do again
  /// within ten cycles.
  early,

  /// 60 days or more without bleeding.
  late,
}

/// Why History calls the cycles irregular; a null field did not apply.
@immutable
class CycleIrregularity {
  const CycleIrregularity({this.spread, this.gap, this.stage});

  /// Days between the shortest and longest cycle of the last six months,
  /// when 17 or more.
  final int? spread;

  /// The longest stretch without bleeding in the last six months, when 60
  /// days or more; the one up to today only with the Perimenopause chip.
  final int? gap;

  /// With the Perimenopause chip, the stage the cycles fit.
  final TransitionStage? stage;
}

/// What [periods] and the bleeding in [logs] say on [today], or null when
/// nothing is irregular. Cycles and gaps that overlap a pausing life
/// factor do not count. With [perimenopause], the STRAW+10 stage too.
CycleIrregularity? cycleIrregularity(
  List<PeriodEvent> periods,
  List<DailyLog> logs, {
  required DateTime today,
  List<LifeFactor> factors = const [],
  bool perimenopause = false,
}) {
  final day = dateOnly(today);
  final sixMonthsAgo = DateTime(day.year, day.month - 6, day.day);
  final aYearAgo = DateTime(day.year - 1, day.month, day.day);
  final starts = periods.map((p) => p.startDate).sorted(_byDay);
  final cycles = [
    for (var i = 1; i < starts.length; i++)
      if (!cycleOverlapsFactor(starts[i - 1], starts[i], factors))
        (end: starts[i], days: daysBetween(starts[i - 1], starts[i])),
  ];
  final recent = [
    for (final c in cycles)
      if (!c.end.isBefore(sixMonthsAgo)) c.days,
  ];
  final spread = recent.length < 2 ? 0 : recent.max - recent.min;

  final bleeding = _bleedingDays(periods, logs, today: day);
  final stretches = [
    for (var i = 1; i < bleeding.length; i++)
      if (!cycleOverlapsFactor(bleeding[i - 1], bleeding[i], factors))
        (end: bleeding[i], days: daysBetween(bleeding[i - 1], bleeding[i]) - 1),
    // Without the chip a late period is Today's to mention, not History's.
    if (bleeding.lastOrNull case final last?
        when perimenopause && !cycleOverlapsFactor(last, day, factors))
      (end: day, days: daysBetween(last, day)),
  ];
  int longestSince(DateTime since) =>
      stretches
          .where((s) => !s.end.isBefore(since))
          .map((s) => s.days)
          .maxOrNull ??
      0;
  final gap = longestSince(sixMonthsAgo);

  TransitionStage? stage;
  if (perimenopause) {
    final lastTen = cycles.skip(math.max(0, cycles.length - stageCycles));
    final lengths = [for (final c in lastTen) c.days];
    final jumps = [
      for (var i = 1; i < lengths.length; i++)
        if ((lengths[i] - lengths[i - 1]).abs() >= stageJumpDays) i,
    ];
    stage = longestSince(aYearAgo) >= longGapDays
        ? TransitionStage.late
        : jumps.length >= 2
        ? TransitionStage.early
        : null;
  }
  if (spread < irregularSpreadDays && gap < longGapDays && stage == null) {
    return null;
  }
  return CycleIrregularity(
    spread: spread >= irregularSpreadDays ? spread : null,
    gap: gap >= longGapDays ? gap : null,
    stage: stage,
  );
}

int _byDay(DateTime a, DateTime b) => a.compareTo(b);

/// Apple's irregular-cycle rule: this many days between the shortest and
/// longest cycle of the last six months.
const int irregularSpreadDays = 17;

/// STRAW+10's late transition: this many days without bleeding.
const int longGapDays = 60;

/// STRAW+10's early transition: consecutive cycles this many days apart,
/// twice within [stageCycles] cycles.
const int stageJumpDays = 7;
const int stageCycles = 10;
