import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/domain/cycle_predictor.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/health_prediction.dart';
import 'package:lilith/domain/health_profile.dart';
import 'package:lilith/domain/life_factor.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/temperature_reading.dart';

const predictor = CyclePredictor();
final today = DateTime(2026, 6, 20);

List<PeriodEvent> periodsOn(List<DateTime> starts) => [
  for (final s in starts) PeriodEvent(startDate: s),
];

/// Three 28-day cycles, the last starting on 1 Jun.
final List<PeriodEvent> regular = periodsOn([
  DateTime(2026, 3, 9),
  DateTime(2026, 4, 6),
  DateTime(2026, 5, 4),
  DateTime(2026, 6),
]);

/// Readings from 1 Jun with a sustained rise from 12 Jun.
final List<TemperatureReading> withShift = [
  for (var d = 1; d <= 19; d++)
    TemperatureReading(
      date: DateTime(2026, 6, d),
      celsius: d < 12 ? 36.4 : 36.8,
    ),
];

void main() {
  perimenopauseTests();

  test('predicts from the periods and readings in the data', () {
    final p = predictor.forData(HealthData(periods: regular), today: today);
    expect(p.method, PredictionMethod.cycleAverage);
    expect(p.predictedNextPeriod, DateTime(2026, 6, 29));
  });

  test('hormonal contraception on the profile stops the shift search', () {
    final data = HealthData(
      periods: regular,
      readings: withShift,
      profile: HealthProfile(contraception: Contraception.combinedPill),
    );
    final p = predictor.forData(data, today: today);
    expect(p.shiftSuppressed, isTrue);
    expect(p.method, PredictionMethod.cycleAverage);
  });

  test('irregular cycles on the profile cap the confidence at low', () {
    final data = HealthData(
      periods: regular,
      profile: HealthProfile(regularity: CycleRegularity.irregular),
    );
    expect(
      predictor.forData(data, today: today).confidence,
      PredictionConfidence.low,
    );
  });

  test('the usual cycle length seeds a first prediction', () {
    final data = HealthData(
      periods: periodsOn([DateTime(2026, 6)]),
      profile: HealthProfile(usualCycleLength: 32),
    );
    final p = predictor.forData(data, today: today);
    expect(p.method, PredictionMethod.usualCycleLength);
    expect(p.predictedNextPeriod, DateTime(2026, 7, 3));
  });

  test('a pregnancy on the profile pauses predictions', () {
    final data = HealthData(
      periods: regular,
      profile: HealthProfile(
        lifeFactors: [
          LifeFactor(
            kind: LifeFactorKind.pregnant,
            start: DateTime(2026, 6, 10),
          ),
        ],
      ),
    );
    expect(
      predictor.forData(data, today: today).method,
      PredictionMethod.paused,
    );
  });
}

void perimenopauseTests() {
  final chip = HealthProfile(
    conditions: const {ReproductiveCondition.perimenopause},
  );
  // Cycles of 26, 40 and 31 days, the last starting on 12 May.
  final varying = periodsOn([
    DateTime(2026, 2, 4),
    DateTime(2026, 3, 2),
    DateTime(2026, 4, 11),
    DateTime(2026, 5, 12),
  ]);

  test('the Perimenopause chip gives a window', () {
    final p = predictor.forData(
      HealthData(periods: varying, profile: chip),
      today: DateTime(2026, 5, 20),
    );
    expect(p.windowStart, DateTime(2026, 6, 7));
    expect(p.windowEnd, DateTime(2026, 6, 21));
  });

  test('a year after the last spotting day nothing is predicted', () {
    final spotted = DateTime(2026, 6, 2);
    final p = predictor.forData(
      HealthData(
        periods: varying,
        dailyLogs: [DailyLog(date: spotted, flow: FlowIntensity.spotting)],
        profile: chip,
      ),
      today: DateTime(2027, 6, 2),
    );
    expect(p.method, PredictionMethod.yearWithoutPeriod);
    expect(p.lastBleeding, spotted);
  });

  group('bleeding again after a year without', () {
    // Over a year after the last period, which started on 12 May 2026.
    final spotted = DateTime(2027, 6);

    CyclePrediction predictWith({
      required DateTime on,
      List<PeriodEvent> later = const [],
      bool spotting = true,
      bool perimenopause = true,
    }) => predictor.forData(
      HealthData(
        periods: [...varying, ...later],
        dailyLogs: [
          if (spotting) DailyLog(date: spotted, flow: FlowIntensity.spotting),
        ],
        profile: perimenopause ? chip : HealthProfile(),
      ),
      today: on,
    );

    test('a day of flow or spotting alone waits for a logged period', () {
      final p = predictWith(on: DateTime(2027, 6, 5));
      expect(p.method, PredictionMethod.awaitingPeriod);
      expect(p.isOnHold, isTrue);
      expect(p.predictedNextPeriod, isNull);
      expect(p.windowStart, isNull);
      expect(p.lastBleeding, isNull);
    });

    test('a period logged after it predicts again, as a window', () {
      final p = predictWith(
        later: periodsOn([DateTime(2027, 6, 20)]),
        on: DateTime(2027, 6, 25),
      );
      expect(p.method, PredictionMethod.cycleAverage);
      expect(p.windowStart, DateTime(2027, 7, 16));
      expect(p.windowEnd, DateTime(2027, 7, 30));
    });

    test('a period logged a year on predicts again from it', () {
      final p = predictWith(
        later: periodsOn([spotted]),
        spotting: false,
        on: DateTime(2027, 6, 5),
      );
      expect(p.method, PredictionMethod.cycleAverage);
      expect(p.windowStart, DateTime(2027, 6, 27));
    });

    test('without the chip, flow alone is not special', () {
      final p = predictWith(perimenopause: false, on: DateTime(2027, 6, 5));
      expect(p.isOnHold, isFalse);
    });
  });
}
