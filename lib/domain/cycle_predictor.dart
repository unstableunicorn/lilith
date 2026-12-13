// Predict the next period from period starts and skin temperature.
//
// After ovulation, progesterone lifts resting temperature by about 0.2–0.5 °C
// for the luteal phase, which is fairly constant in length. A sustained rise
// therefore dates ovulation, and ovulation plus the luteal length dates the
// next period. Without a visible rise, the average cycle length is used.

import 'dart:math' as math;

import 'package:lilith/domain/day.dart';
import 'package:lilith/domain/life_factor.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/temperature_reading.dart';
import 'package:lilith/domain/wearable_night.dart';

/// Which temperature series a shift was looked for in.
enum TemperatureSeries {
  none,

  /// Logged readings in °C.
  absolute,

  /// A wearable's nightly skin temperature.
  wearable,
}

/// How a prediction was derived.
enum PredictionMethod {
  insufficientData,

  /// No real cycle yet; the next period is the user's usual cycle length
  /// after the last start.
  usualCycleLength,
  cycleAverage,
  temperatureShift,

  /// A life factor is in force: nothing is predicted.
  paused,

  /// A life factor has ended and no period has been logged since: nothing
  /// to predict from until one is.
  awaitingPeriod,

  /// In perimenopause, a year has passed since the last bleeding, when
  /// menopause is usually confirmed: nothing is predicted.
  yearWithoutPeriod,
}

enum PredictionConfidence { none, low, medium, high }

/// The outcome of [CyclePredictor.predict]. Dates are midnight.
class CyclePrediction {
  const CyclePrediction({
    required this.method,
    required this.confidence,
    this.predictedNextPeriod,
    this.lastPeriodStart,
    this.currentCycleDay,
    this.estimatedOvulation,
    this.averageCycleLength,
    this.cycleCount = 0,
    this.lutealLength,
    this.averagePeriodLength,
    this.periodCount = 0,
    this.shiftSuppressed = false,
    this.shiftSeries = TemperatureSeries.none,
    this.pausedBy,
    this.windowStart,
    this.windowEnd,
    this.lastBleeding,
  });

  /// The life factor in force, when [method] is [PredictionMethod.paused].
  final LifeFactor? pausedBy;

  /// In perimenopause, the first and last day the next period may start:
  /// the last start plus the shortest and the longest recent cycle.
  final DateTime? windowStart;
  final DateTime? windowEnd;

  /// The last day of bleeding, when [method] is
  /// [PredictionMethod.yearWithoutPeriod].
  final DateTime? lastBleeding;

  /// True when nothing is predicted: a life factor is in force or just
  /// ended, or a year has passed without a period in perimenopause.
  bool get isOnHold =>
      method == PredictionMethod.paused ||
      method == PredictionMethod.awaitingPeriod ||
      method == PredictionMethod.yearWithoutPeriod;

  final PredictionMethod method;
  final PredictionConfidence confidence;
  final DateTime? predictedNextPeriod;
  final DateTime? lastPeriodStart;

  /// Day of the current cycle, where the last period start is day 1.
  final int? currentCycleDay;

  /// Ovulation dated from the temperature shift, when one was found.
  final DateTime? estimatedOvulation;

  /// Mean of the plausible recorded cycle lengths, when there is one.
  final double? averageCycleLength;

  /// How many plausible cycle lengths went into [averageCycleLength].
  final int cycleCount;

  /// The luteal length added to [estimatedOvulation], when a shift was used.
  final int? lutealLength;

  /// Mean length in days of the periods whose end is known, leaving out one
  /// that ended in the last few days and may still be going.
  final double? averagePeriodLength;

  /// How many periods went into [averagePeriodLength].
  final int periodCount;

  /// True when the temperature route was not tried, under hormonal
  /// contraception.
  final bool shiftSuppressed;

  /// The series the shift was looked for in: the one with more points in
  /// the current cycle, readings on a tie.
  final TemperatureSeries shiftSeries;

  /// Calendar days from [today] to [predictedNextPeriod]; negative when
  /// overdue.
  int? daysUntilNextPeriod(DateTime today) {
    final next = predictedNextPeriod;
    return next == null ? null : daysBetween(today, next);
  }

  /// Where [today] falls against the window; null without one.
  WindowPlace? windowPlace(DateTime today) {
    final (start, end) = (windowStart, windowEnd);
    if (start == null || end == null) return null;
    final day = dateOnly(today);
    if (day.isBefore(start)) return WindowPlace.ahead;
    return day.isAfter(end) ? WindowPlace.passed : WindowPlace.open;
  }
}

/// Where a day falls against the perimenopause window.
enum WindowPlace {
  /// Before its first day.
  ahead,

  /// On or between its first and last day.
  open,

  /// After its last day.
  passed,
}

/// Pure prediction over logged readings and period starts.
class CyclePredictor {
  const CyclePredictor();

  /// Luteal length used until the user's own history can measure it.
  static const int defaultLutealLength = 14;

  /// Cycle length used when only one period has been logged.
  static const int defaultCycleLength = 28;

  /// How many of the latest cycles the perimenopause window spans.
  static const int windowCycles = 6;

  /// Rise above the follicular baseline that counts as a shift, in °C.
  static const double shiftThreshold = 0.2;

  /// Consecutive elevated readings needed to confirm a shift.
  static const int sustainedDays = 3;

  /// A period that ended this recently may still be going, so its length
  /// is left out of the average.
  static const int settlingDays = 3;

  /// Predict relative to [today]; readings after it are ignored. With
  /// [perimenopause], cycles up to a year long count, the next period is
  /// also given as a window, and nothing is predicted a year after
  /// [lastBleeding], nor after [bledAfterYear] until a period starts.
  CyclePrediction predict({
    required List<TemperatureReading> readings,
    required List<PeriodEvent> periods,
    required DateTime today,
    List<WearableNight> nights = const [],
    int? usualCycleLength,
    bool suppressShift = false,
    PredictionConfidence? maxConfidence,
    List<LifeFactor> factors = const [],
    bool perimenopause = false,
    DateTime? lastBleeding,
    DateTime? bledAfterYear,
  }) {
    final result = _predict(
      readings: readings,
      nights: nights,
      periods: periods,
      today: today,
      usualCycleLength: usualCycleLength,
      suppressShift: suppressShift,
      factors: factors,
      perimenopause: perimenopause,
      lastBleeding: lastBleeding,
      bledAfterYear: bledAfterYear,
    );
    if (result.isOnHold ||
        maxConfidence == null ||
        result.confidence.index <= maxConfidence.index) {
      return result;
    }
    return CyclePrediction(
      method: result.method,
      confidence: maxConfidence,
      predictedNextPeriod: result.predictedNextPeriod,
      lastPeriodStart: result.lastPeriodStart,
      currentCycleDay: result.currentCycleDay,
      estimatedOvulation: result.estimatedOvulation,
      averageCycleLength: result.averageCycleLength,
      cycleCount: result.cycleCount,
      lutealLength: result.lutealLength,
      averagePeriodLength: result.averagePeriodLength,
      periodCount: result.periodCount,
      shiftSuppressed: result.shiftSuppressed,
      shiftSeries: result.shiftSeries,
      windowStart: result.windowStart,
      windowEnd: result.windowEnd,
    );
  }

  CyclePrediction _predict({
    required List<TemperatureReading> readings,
    required List<WearableNight> nights,
    required List<PeriodEvent> periods,
    required DateTime today,
    required int? usualCycleLength,
    required bool suppressShift,
    required List<LifeFactor> factors,
    required bool perimenopause,
    required DateTime? lastBleeding,
    required DateTime? bledAfterYear,
  }) {
    final now = dateOnly(today);
    final sorted = [...periods]
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final pausedBy = activeFactor(factors, today: now);
    if (sorted.isEmpty && pausedBy == null) {
      return const CyclePrediction(
        method: PredictionMethod.insufficientData,
        confidence: PredictionConfidence.none,
      );
    }
    final starts = sorted.map((p) => p.startDate).toList();
    // A cycle that overlaps a life factor says nothing about a usual one.
    final cycleLengths = [
      for (var i = 1; i < starts.length; i++)
        if (!cycleOverlapsFactor(starts[i - 1], starts[i], factors))
          daysBetween(starts[i - 1], starts[i]),
    ].where((d) => d > 10 && d < (perimenopause ? 366 : 90)).toList();
    if (pausedBy != null ||
        factorSinceLastPeriod(factors, sorted, today: now)) {
      return CyclePrediction(
        method: pausedBy != null
            ? PredictionMethod.paused
            : PredictionMethod.awaitingPeriod,
        confidence: PredictionConfidence.none,
        averageCycleLength: cycleLengths.isEmpty
            ? null
            : cycleLengths.reduce((a, b) => a + b) / cycleLengths.length,
        cycleCount: cycleLengths.length,
        pausedBy: pausedBy,
      );
    }
    if (lastBleeding case final bled?
        when perimenopause &&
            !now.isBefore(DateTime(bled.year + 1, bled.month, bled.day))) {
      return CyclePrediction(
        method: PredictionMethod.yearWithoutPeriod,
        confidence: PredictionConfidence.none,
        lastBleeding: bled,
      );
    }
    // Flow or spotting after that year is no period to predict from.
    if (bledAfterYear case final bled?
        when perimenopause && starts.last.isBefore(bled)) {
      return const CyclePrediction(
        method: PredictionMethod.awaitingPeriod,
        confidence: PredictionConfidence.none,
      );
    }

    final lastStart = starts.last;
    final recent = cycleLengths.skip(
      math.max(0, cycleLengths.length - windowCycles),
    );
    final (shortest, longest) = recent.length < 2
        ? (0, 0)
        : (recent.reduce(math.min), recent.reduce(math.max));
    final hasWindow = perimenopause && shortest < longest;
    final windowStart = hasWindow ? addDays(lastStart, shortest) : null;
    final windowEnd = hasWindow ? addDays(lastStart, longest) : null;
    final currentCycleDay = daysBetween(lastStart, now) + 1;
    final average = cycleLengths.isEmpty
        ? null
        : cycleLengths.reduce((a, b) => a + b) / cycleLengths.length;
    final periodLengths = [
      for (final p in sorted)
        if (p.lengthDays case final n?)
          if (daysBetween(p.endDate!, now) > settlingDays) n,
    ];
    final averagePeriod = periodLengths.isEmpty
        ? null
        : periodLengths.reduce((a, b) => a + b) / periodLengths.length;

    final absolute = [for (final r in readings) (r.date, r.celsius)];
    final changes = [for (final d in nights) (d.date, d.celsius)];
    final (series, points) = _seriesFor(absolute, changes, sorted.last, now);
    final ovulation = suppressShift
        ? null
        : _detectOvulation(points, sorted.last, now);
    if (ovulation != null) {
      final luteal =
          _historicalLutealLength(points, sorted) ?? defaultLutealLength;
      return CyclePrediction(
        method: PredictionMethod.temperatureShift,
        confidence: cycleLengths.length >= 2
            ? PredictionConfidence.high
            : PredictionConfidence.medium,
        predictedNextPeriod: addDays(ovulation, luteal),
        lastPeriodStart: lastStart,
        currentCycleDay: currentCycleDay,
        estimatedOvulation: ovulation,
        averageCycleLength: average,
        cycleCount: cycleLengths.length,
        lutealLength: luteal,
        averagePeriodLength: averagePeriod,
        periodCount: periodLengths.length,
        shiftSuppressed: suppressShift,
        shiftSeries: series,
      );
    }

    if (cycleLengths.isEmpty && usualCycleLength != null) {
      return CyclePrediction(
        method: PredictionMethod.usualCycleLength,
        confidence: PredictionConfidence.low,
        predictedNextPeriod: addDays(lastStart, usualCycleLength),
        lastPeriodStart: lastStart,
        currentCycleDay: currentCycleDay,
        averagePeriodLength: averagePeriod,
        periodCount: periodLengths.length,
        shiftSuppressed: suppressShift,
      );
    }

    return CyclePrediction(
      method: PredictionMethod.cycleAverage,
      confidence: switch (cycleLengths.length) {
        >= 3 => PredictionConfidence.high,
        2 => PredictionConfidence.medium,
        _ => PredictionConfidence.low,
      },
      predictedNextPeriod: addDays(
        lastStart,
        (average ?? defaultCycleLength).round(),
      ),
      lastPeriodStart: lastStart,
      currentCycleDay: currentCycleDay,
      averageCycleLength: average,
      cycleCount: cycleLengths.length,
      averagePeriodLength: averagePeriod,
      periodCount: periodLengths.length,
      shiftSuppressed: suppressShift,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );
  }

  /// The series with more points in the current cycle; readings on a tie.
  /// Skin runs below core and differs by device, so its nights are judged
  /// against their own early-cycle mean just as readings are.
  (TemperatureSeries, List<(DateTime, double)>) _seriesFor(
    List<(DateTime, double)> absolute,
    List<(DateTime, double)> nights,
    PeriodEvent period,
    DateTime until,
  ) {
    int inCycle(List<(DateTime, double)> points) => points
        .where((p) => !p.$1.isBefore(period.startDate) && !p.$1.isAfter(until))
        .length;
    if (absolute.isEmpty && nights.isEmpty) {
      return (TemperatureSeries.none, const []);
    }
    return inCycle(nights) > inCycle(absolute)
        ? (TemperatureSeries.wearable, nights)
        : (TemperatureSeries.absolute, absolute);
  }

  /// The day before the first [sustainedDays] consecutive points at least
  /// [shiftThreshold] above the follicular baseline, or null without one.
  /// Points on the period's known days are left out: they run warm.
  DateTime? _detectOvulation(
    List<(DateTime, double)> points,
    PeriodEvent period,
    DateTime until,
  ) {
    final from = period.endDate == null
        ? period.startDate
        : addDays(period.endDate!, 1);
    final cycle =
        points
            .where((p) => !p.$1.isBefore(from) && !p.$1.isAfter(until))
            .toList()
          ..sort((a, b) => a.$1.compareTo(b.$1));
    if (cycle.length < 4 + sustainedDays) return null;

    // Baseline: up to five early points, never more than half the cycle.
    final baselineCount = cycle.length ~/ 2 < 5 ? cycle.length ~/ 2 : 5;
    if (baselineCount < 3) return null;
    final baseline =
        cycle.take(baselineCount).map((p) => p.$2).reduce((a, b) => a + b) /
        baselineCount;

    for (var i = baselineCount; i <= cycle.length - sustainedDays; i++) {
      final window = cycle.sublist(i, i + sustainedDays);
      if (window.every((p) => p.$2 >= baseline + shiftThreshold)) {
        return addDays(cycle[i].$1, -1);
      }
    }
    return null;
  }

  /// Mean ovulation-to-period gap over past cycles with a visible shift.
  int? _historicalLutealLength(
    List<(DateTime, double)> points,
    List<PeriodEvent> periods,
  ) {
    final lengths = <int>[];
    for (var i = 0; i < periods.length - 1; i++) {
      final next = periods[i + 1].startDate;
      final ovulation = _detectOvulation(points, periods[i], addDays(next, -1));
      if (ovulation == null) continue;
      final length = daysBetween(ovulation, next);
      if (length >= 9 && length <= 17) lengths.add(length);
    }
    if (lengths.isEmpty) return null;
    return (lengths.reduce((a, b) => a + b) / lengths.length).round();
  }
}
