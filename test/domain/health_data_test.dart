import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/domain/body_signs.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/health_profile.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/remedy_feedback.dart';
import 'package:lilith/domain/shopping_item.dart';
import 'package:lilith/domain/temperature_reading.dart';

void main() {
  loggedDayTests();
  periodSpanTests();
  withoutDailyLogTests();
  final may1 = DateTime(2026, 5, 1);
  final may2 = DateTime(2026, 5, 2);
  TemperatureReading reading(DateTime d, double c) =>
      TemperatureReading(date: d, celsius: c);

  test('empty has nothing and is not data', () {
    expect(HealthData.empty.hasData, isFalse);
    expect(HealthData.empty.readings, isEmpty);
    expect(HealthData.empty.profile, HealthProfile());
  });

  test('a profile alone is not cycle data', () {
    final d = HealthData.empty.withProfile(
      HealthProfile(conditions: const {ReproductiveCondition.pcos}),
    );
    expect(d.hasData, isFalse);
    expect(d.profile.conditions, {ReproductiveCondition.pcos});
  });

  group('menopause signs on Log', () {
    final chip = HealthProfile(
      conditions: const {ReproductiveCondition.perimenopause},
    );

    test('show only with the Perimenopause chip', () {
      expect(
        HealthData.empty.shownLogGroups,
        isNot(contains(LogGroup.menopause)),
      );
      expect(
        HealthData(profile: chip).shownLogGroups,
        contains(LogGroup.menopause),
      );
    });

    test('switching another group without the chip keeps them for it', () {
      final d = HealthData.empty
          .withLogGroup(LogGroup.sleep, shown: true)
          .withProfile(chip);
      expect(
        d.shownLogGroups,
        containsAll([LogGroup.sleep, LogGroup.menopause]),
      );
    });

    test('once hidden they stay hidden with the chip', () {
      final d = HealthData(profile: chip)
          .withLogGroup(LogGroup.menopause, shown: false);
      expect(d.shownLogGroups, isNot(contains(LogGroup.menopause)));
    });

    test('can be switched on or off only with the chip', () {
      expect(
        HealthData.empty.offeredLogGroups,
        isNot(contains(LogGroup.menopause)),
      );
      expect(HealthData(profile: chip).offeredLogGroups, LogGroup.values);
    });
  });

  group('the set-up guide', () {
    test('shows until it is put away', () {
      expect(HealthData.empty.guideDismissed, isFalse);
    });

    test('once put away, stays away, the data kept', () {
      final before = HealthData.empty.withReading(reading(may1, 36.4));
      final after = before.withGuideDismissed();
      expect(after.guideDismissed, isTrue);
      expect(after.readings, before.readings);
      expect(after, isNot(before));
    });

    test('later changes keep it away', () {
      final d = HealthData.empty.withGuideDismissed().withReading(
        reading(may1, 36.4),
      );
      expect(d.guideDismissed, isTrue);
    });
  });

  group("Today's GP note on bleeding", () {
    test('hiding it keeps the day, through later changes', () {
      final d = HealthData.empty
          .withBleedingCheckHidden(may1)
          .withReading(reading(may1, 36.4));
      expect(d.bleedingCheckHidden, may1);
    });

    test('a hidden note is a change to the data', () {
      expect(
        HealthData.empty.withBleedingCheckHidden(may1),
        isNot(HealthData.empty),
      );
    });
  });

  test('collections cannot be changed from outside', () {
    final d = HealthData.empty.withReading(reading(may1, 36.4));
    expect(d.readings.clear, throwsUnsupportedError);
    expect(
      () => d.shopping.add(const ShoppingItem(name: 'x')),
      throwsUnsupportedError,
    );
  });

  test('is equal by value', () {
    final a = HealthData.empty
        .withReading(reading(may1, 36.4))
        .withPeriod(PeriodEvent(startDate: may1));
    final b = HealthData.empty
        .withPeriod(PeriodEvent(startDate: may1))
        .withReading(reading(may1, 36.4));
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(a.withReading(reading(may2, 36.5))));
  });

  group('readings', () {
    test('one per day: a second reading replaces the first', () {
      final d = HealthData.empty
          .withReading(reading(may1, 36.4))
          .withReading(reading(DateTime(2026, 5, 1, 8), 36.6));
      expect(d.readings, [reading(may1, 36.6)]);
      expect(d.hasData, isTrue);
    });

    test('are kept oldest first', () {
      final d = HealthData.empty
          .withReading(reading(may2, 36.5))
          .withReading(reading(may1, 36.4));
      expect(d.readings.map((r) => r.date), [may1, may2]);
    });

    test('can be removed by day', () {
      final d = HealthData.empty
          .withReading(reading(may1, 36.4))
          .withoutReading(DateTime(2026, 5, 1, 23));
      expect(d.readings, isEmpty);
    });

    test('merge imports many at once, replacing same-day values', () {
      final d = HealthData.empty.withReading(reading(may1, 36.4)).withReadings([
        reading(may1, 36.7),
        reading(may2, 36.5),
      ]);
      expect(d.readings, [reading(may1, 36.7), reading(may2, 36.5)]);
    });
  });

  group('periods', () {
    test('one per day, oldest first, removable', () {
      final d = HealthData.empty
          .withPeriod(PeriodEvent(startDate: may2))
          .withPeriod(PeriodEvent(startDate: may1))
          .withPeriod(PeriodEvent(startDate: DateTime(2026, 5, 1, 6)));
      expect(d.periods.map((p) => p.startDate), [may1, may2]);
      expect(d.withoutPeriod(may1).periods.map((p) => p.startDate), [may2]);
    });
  });

  group('daily logs', () {
    test('one per day, oldest first', () {
      final d = HealthData.empty
          .withDailyLog(DailyLog(date: may2, flow: FlowIntensity.light))
          .withDailyLog(DailyLog(date: may1, flow: FlowIntensity.heavy))
          .withDailyLog(DailyLog(date: may1, flow: FlowIntensity.medium));
      expect(d.dailyLogs.map((l) => l.flow), [
        FlowIntensity.medium,
        FlowIntensity.light,
      ]);
    });

    test('an empty log removes the day', () {
      final d = HealthData.empty
          .withDailyLog(DailyLog(date: may1, flow: FlowIntensity.heavy))
          .withDailyLog(DailyLog(date: may1));
      expect(d.dailyLogs, isEmpty);
    });

    test('logFor finds the day or nothing', () {
      final d = HealthData.empty.withDailyLog(
        DailyLog(date: may1, painLevel: 4),
      );
      expect(d.logFor(DateTime(2026, 5, 1, 12))?.painLevel, 4);
      expect(d.logFor(may2), isNull);
    });
  });

  group('remedy ratings', () {
    test('unrated remedies are untried', () {
      expect(
        HealthData.empty.ratingFor('cramps', 'Heat pack'),
        RemedyRating.untried,
      );
    });

    test('a rating is stored per symptom and remedy', () {
      final d = HealthData.empty.withRating(
        'cramps',
        'Heat pack',
        RemedyRating.helped,
      );
      expect(d.ratingFor('cramps', 'Heat pack'), RemedyRating.helped);
      expect(d.ratingFor('bloating', 'Heat pack'), RemedyRating.untried);
      expect(d.remedyFeedback.single.rating, RemedyRating.helped);
    });

    test('rating untried clears the verdict', () {
      final d = HealthData.empty
          .withRating('cramps', 'Heat pack', RemedyRating.didNotHelp)
          .withRating('cramps', 'Heat pack', RemedyRating.untried);
      expect(d.remedyFeedback, isEmpty);
    });
  });

  group('shopping', () {
    const heat = ShoppingItem(name: 'Heat pack');

    test('adding the same name again, in any case, changes nothing', () {
      final d = HealthData.empty
          .withShoppingItem(heat)
          .withShoppingItem(
            const ShoppingItem(name: 'heat PACK', note: 'again'),
          );
      expect(d.shopping, [heat]);
    });

    test('bought toggles by name and unknown names are ignored', () {
      final d = HealthData.empty
          .withShoppingItem(heat)
          .toggleBought('Heat pack');
      expect(d.shopping.single.bought, isTrue);
      expect(d.toggleBought('Heat pack').shopping.single.bought, isFalse);
      expect(d.toggleBought('Tea'), d);
    });

    test('unbought items come first', () {
      final d = HealthData.empty
          .withShoppingItem(heat)
          .withShoppingItem(const ShoppingItem(name: 'Tea'))
          .toggleBought('Heat pack');
      expect(d.shopping.map((s) => s.name), ['Tea', 'Heat pack']);
    });

    test('items are removed by name', () {
      expect(
        HealthData.empty
            .withShoppingItem(heat)
            .withoutShoppingItem('Heat pack')
            .shopping,
        isEmpty,
      );
    });
  });
}

void withoutDailyLogTests() {
  test('withoutDailyLog drops that day and leaves the others', () {
    final a = DailyLog(date: DateTime(2026, 6, 9), flow: FlowIntensity.light);
    final b = DailyLog(date: DateTime(2026, 6, 10), painLevel: 3);
    final data = HealthData().withDailyLog(a).withDailyLog(b);
    expect(data.withoutDailyLog(DateTime(2026, 6, 10, 15)).dailyLogs, [a]);
    expect(data.withoutDailyLog(DateTime(2026, 1, 1)), data);
  });
}

void periodSpanTests() {
  final may1 = DateTime(2026, 5, 1);
  PeriodEvent period(int start, {int? end}) => PeriodEvent(
    startDate: DateTime(2026, 5, start),
    endDate: end == null ? null : DateTime(2026, 5, end),
  );

  test('a new period replaces one with the same start', () {
    final d = HealthData.empty
        .withPeriod(period(1))
        .withPeriod(period(1, end: 5));
    expect(d.periods, [period(1, end: 5)]);
  });

  test('an earlier period reaching into the new one ends the day before', () {
    final d = HealthData.empty
        .withPeriod(period(1, end: 10))
        .withPeriod(period(6, end: 9));
    expect(d.periods, [period(1, end: 5), period(6, end: 9)]);
  });

  test('a period starting inside the new span goes', () {
    final d = HealthData.empty
        .withPeriod(period(8))
        .withPeriod(period(20))
        .withPeriod(period(6, end: 9));
    expect(d.periods, [period(6, end: 9), period(20)]);
  });

  test('periods apart from the new one are untouched', () {
    final d = HealthData.empty
        .withPeriod(period(1, end: 4))
        .withPeriod(period(10, end: 14));
    expect(d.periods, [period(1, end: 4), period(10, end: 14)]);
    expect(d.withPeriod(period(20)).periods, hasLength(3));
  });

  test('without the end an earlier open period is left alone', () {
    final d = HealthData.empty.withPeriod(period(1)).withPeriod(period(3));
    expect(d.periods, [period(1), period(3)]);
    expect(may1, period(1).startDate);
  });
}

void loggedDayTests() {
  DateTime june(int d) => DateTime(2026, 6, d);

  test('logging a bleeding day starts a period; a dry day ends it', () {
    var d = HealthData.empty.withLoggedDay(
      DailyLog(date: june(1), flow: FlowIntensity.medium),
    );
    expect(d.periods, [PeriodEvent(startDate: june(1), endDate: june(1))]);
    d = d.withLoggedDay(DailyLog(date: june(2), flow: FlowIntensity.light));
    expect(d.periods.single.endDate, june(2));
    d = d.withLoggedDay(DailyLog(date: june(2), painLevel: 3));
    expect(d.periods.single.endDate, june(1));
    expect(d.logFor(june(2))!.painLevel, 3);
  });

  test('a dry log on a day that was not bleeding keeps a started period', () {
    final started = HealthData.empty.withPeriod(
      PeriodEvent(startDate: june(1)),
    );
    final symptoms = started.withLoggedDay(
      DailyLog(date: june(1), symptoms: const {Symptom.cramps}),
    );
    expect(symptoms.periods, started.periods);
    final again = symptoms.withLoggedDay(
      DailyLog(date: june(1), symptoms: const {Symptom.cramps}, painLevel: 2),
    );
    expect(again.periods, started.periods);
  });

  test('clearing a day with an empty log removes the log and relinks', () {
    final d = HealthData.empty
        .withLoggedDay(DailyLog(date: june(1), flow: FlowIntensity.medium))
        .withLoggedDay(DailyLog(date: june(1)));
    expect(d.dailyLogs, isEmpty);
    expect(d.periods, isEmpty);
  });
}
