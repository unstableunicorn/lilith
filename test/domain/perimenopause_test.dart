import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/day.dart';
import 'package:lilith/domain/life_factor.dart';
import 'package:lilith/domain/perimenopause.dart';
import 'package:lilith/domain/period_event.dart';

DateTime may(int d) => DateTime(2026, 5, d);

void main() {
  group('lastBleedingDay', () {
    final cases = <(String, List<PeriodEvent>, List<DailyLog>, DateTime?)>[
      ('nothing logged', const [], const [], null),
      (
        'a period with a known end',
        [PeriodEvent(startDate: may(2), endDate: may(6))],
        const [],
        may(6),
      ),
      (
        'a period without an end: its start',
        [PeriodEvent(startDate: may(2))],
        const [],
        may(2),
      ),
      (
        'spotting after the last period',
        [PeriodEvent(startDate: may(2), endDate: may(6))],
        [DailyLog(date: may(15), flow: FlowIntensity.spotting)],
        may(15),
      ),
      (
        'a day logged without flow',
        [PeriodEvent(startDate: may(2), endDate: may(6))],
        [
          DailyLog(date: may(15), symptoms: const {Symptom.headache}),
        ],
        may(6),
      ),
      (
        'bleeding after today',
        [PeriodEvent(startDate: may(2), endDate: may(6))],
        [DailyLog(date: may(25), flow: FlowIntensity.light)],
        may(6),
      ),
    ];
    for (final (name, periods, logs, want) in cases) {
      test(name, () {
        expect(lastBleedingDay(periods, logs, today: may(20)), want);
      });
    }
  });

  group('cycleIrregularity', () {
    final first = DateTime(2026, 1, 5);

    /// Five-day periods from [first], each [lengths] days after the last.
    List<PeriodEvent> periodsOf(List<int> lengths) {
      var start = first;
      final periods = <PeriodEvent>[];
      for (final days in [0, ...lengths]) {
        start = addDays(start, days);
        periods.add(PeriodEvent(startDate: start, endDate: addDays(start, 4)));
      }
      return periods;
    }

    (int?, int?, TransitionStage?)? found(
      List<PeriodEvent> periods, {
      List<DailyLog> logs = const [],
      List<LifeFactor> factors = const [],
      bool chip = false,
      int daysIn = 10,
    }) {
      final i = cycleIrregularity(
        periods,
        logs,
        today: addDays(periods.last.startDate, daysIn),
        factors: factors,
        perimenopause: chip,
      );
      return i == null ? null : (i.spread, i.gap, i.stage);
    }

    final cases = <(String, List<int>, bool, (int?, int?, TransitionStage?)?)>[
      ('regular cycles', [28, 29, 27, 28, 30], false, null),
      (
        'a spread of 17 days in six months',
        [24, 41, 28],
        false,
        (17, null, null),
      ),
      ('a spread of 16 is not irregular', [24, 40, 28], false, null),
      (
        'a long cycle that ended over six months ago',
        [45, 28, 28, 28, 28, 28, 28, 28],
        false,
        null,
      ),
      ('60 days or more without bleeding', [30, 66, 30], false, (36, 61, null)),
      (
        'with the chip, that is the late stage',
        [30, 66, 30],
        true,
        (36, 61, TransitionStage.late),
      ),
      (
        'jumps of 7 days or more, again within ten cycles',
        [28, 36, 28, 37],
        false,
        null,
      ),
      (
        'with the chip, that is the early stage',
        [28, 36, 28, 37],
        true,
        (null, null, TransitionStage.early),
      ),
      ('one jump of 7 days is not a stage', [28, 35, 34, 33], true, null),
    ];
    for (final (name, lengths, chip, want) in cases) {
      test(name, () => expect(found(periodsOf(lengths), chip: chip), want));
    }

    test('the stretch up to today counts only with the chip', () {
      final periods = periodsOf(const []);
      expect(found(periods, daysIn: 70), isNull);
      expect(found(periods, daysIn: 70, chip: true), (
        null,
        66,
        TransitionStage.late,
      ));
    });

    test('spotting breaks a stretch', () {
      final periods = periodsOf(const []);
      final spotted = DailyLog(
        date: addDays(periods.single.startDate, 40),
        flow: FlowIntensity.spotting,
      );
      expect(found(periods, logs: [spotted], daysIn: 70, chip: true), isNull);
    });

    test('a pregnancy in force stops the stretch to today counting', () {
      final periods = periodsOf(const []);
      final pregnant = LifeFactor(
        kind: LifeFactorKind.pregnant,
        start: addDays(periods.single.startDate, 20),
      );
      expect(
        found(periods, factors: [pregnant], daysIn: 70, chip: true),
        isNull,
      );
    });
  });

  group('bleedingAfterYear', () {
    DateTime d(int y, int m, int day) => DateTime(y, m, day);
    PeriodEvent period(DateTime start) =>
        PeriodEvent(startDate: start, endDate: addDays(start, 4));
    DailyLog spotting(DateTime day) =>
        DailyLog(date: day, flow: FlowIntensity.spotting);

    final cases = <(String, List<PeriodEvent>, List<DailyLog>, DateTime?)>[
      ('nothing logged', const [], const [], null),
      (
        'periods a month apart',
        [period(d(2026, 4, 1)), period(d(2026, 5, 1))],
        const [],
        null,
      ),
      (
        'a period a year after the last bleeding',
        [period(d(2025, 1, 6)), period(d(2026, 1, 10))],
        const [],
        d(2026, 1, 10),
      ),
      (
        'spotting a year after the last bleeding',
        [period(d(2025, 1, 6))],
        [spotting(d(2026, 2, 1))],
        d(2026, 2, 1),
      ),
      (
        'eleven months is not a year',
        [period(d(2025, 3, 6)), period(d(2026, 2, 6))],
        const [],
        null,
      ),
      (
        'spotting in between restarts the year',
        [period(d(2025, 1, 6)), period(d(2026, 1, 10))],
        [spotting(d(2025, 3, 1))],
        null,
      ),
      (
        'bleeding after today does not count',
        [period(d(2025, 1, 6)), period(d(2026, 7, 1))],
        const [],
        null,
      ),
    ];
    for (final (name, periods, logs, want) in cases) {
      test(name, () {
        expect(bleedingAfterYear(periods, logs, today: d(2026, 6, 1)), want);
      });
    }
  });

  group('comesAYearOn', () {
    final day = DateTime(2026, 6, 1);
    PeriodEvent period(DateTime start) =>
        PeriodEvent(startDate: start, endDate: addDays(start, 4));

    final cases = <(String, List<PeriodEvent>, List<DailyLog>, bool)>[
      ('no bleeding before', const [], const [], false),
      (
        'a period ended over a year before',
        [period(DateTime(2025, 5, 1))],
        const [],
        true,
      ),
      ('a period a month before', [period(DateTime(2026, 5))], const [], false),
      (
        'spotting within the year',
        [period(DateTime(2025, 5, 1))],
        [DailyLog(date: DateTime(2025, 9), flow: FlowIntensity.spotting)],
        false,
      ),
      (
        'bleeding on the day itself is not before it',
        [period(DateTime(2025, 5, 1))],
        [DailyLog(date: day, flow: FlowIntensity.light)],
        true,
      ),
      (
        'bleeding after the day is not before it',
        [period(DateTime(2025, 5, 1)), period(DateTime(2026, 6, 20))],
        const [],
        true,
      ),
    ];
    for (final (name, periods, logs, want) in cases) {
      test(name, () => expect(comesAYearOn(day, periods, logs), want));
    }
  });
}
