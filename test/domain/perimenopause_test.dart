import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/domain/daily_log.dart';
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
}
