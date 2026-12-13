import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/domain/cycle_predictor.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_profile.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/ui/core/dates.dart';
import 'package:lilith/ui/home/home_view_model.dart';

import '../../fakes/fake_pod_service.dart';

/// Today's view model with the Perimenopause chip ticked.
void main() {
  late HealthRepository repo;
  late DateTime today;

  // Cycles of 26, 40 and 31 days; the window is 7 to 21 Jun.
  final starts = [
    DateTime(2026, 2, 4),
    DateTime(2026, 3, 2),
    DateTime(2026, 4, 11),
    DateTime(2026, 5, 12),
  ];

  Future<HomeViewModel> seed({
    bool chip = true,
    DateTime? lastEnd,
    DateTime? laterStart,
    DailyLog? laterLog,
  }) async {
    repo = HealthRepository(FakePodService(), protection: DataProtection.plain);
    await repo.load();
    await repo.apply((d) {
      var next = d.withProfile(
        HealthProfile(
          conditions: {if (chip) ReproductiveCondition.perimenopause},
        ),
      );
      for (final s in starts) {
        next = next.withPeriod(
          PeriodEvent(startDate: s, endDate: s == starts.last ? lastEnd : null),
        );
      }
      if (laterStart != null) {
        next = next.withPeriod(PeriodEvent(startDate: laterStart));
      }
      if (laterLog != null) next = next.withDailyLog(laterLog);
      return next;
    });
    return HomeViewModel(repo, now: () => today);
  }

  String day(DateTime d) => formatShortDate(d, today: today);

  test('without the chip the headline names the predicted day', () async {
    today = DateTime(2026, 6);
    final vm = await seed(chip: false);
    expect(vm.windowPlace, isNull);
    expect(
      vm.nextPeriodHeadline,
      contains(day(vm.prediction.predictedNextPeriod!)),
    );
  });

  group('with the chip the headline is the window', () {
    final cases = <(String, DateTime, WindowPlace, List<DateTime>)>[
      (
        'ahead: both ends',
        DateTime(2026, 6),
        WindowPlace.ahead,
        [DateTime(2026, 6, 7), DateTime(2026, 6, 21)],
      ),
      (
        'open: its last day',
        DateTime(2026, 6, 10),
        WindowPlace.open,
        [DateTime(2026, 6, 21)],
      ),
      (
        'passed: both ends',
        DateTime(2026, 6, 25),
        WindowPlace.passed,
        [DateTime(2026, 6, 7), DateTime(2026, 6, 21)],
      ),
    ];
    for (final (name, on, place, named) in cases) {
      test(name, () async {
        today = on;
        final vm = await seed();
        expect(vm.windowPlace, place);
        for (final d in named) {
          expect(vm.nextPeriodHeadline, contains(day(d)));
        }
      });
    }
  });

  test('how it was worked out names the shortest and longest cycle', () async {
    today = DateTime(2026, 6);
    final vm = await seed();
    final how = vm.howText(vm.prediction);
    expect(how, contains('26'));
    expect(how, contains('40'));
  });

  test('a year after the last bleeding: no headline, and since when', () async {
    final lastEnd = DateTime(2026, 5, 16);
    today = DateTime(2027, 5, 16);
    final vm = await seed(lastEnd: lastEnd);
    expect(vm.prediction.method, PredictionMethod.yearWithoutPeriod);
    expect(vm.nextPeriodHeadline, isNull);
    expect(vm.howText(vm.prediction), contains(day(lastEnd)));
  });

  group('the GP note on bleeding a year on', () {
    final bled = DateTime(2027, 7);

    Future<HomeViewModel> seedBleed({bool chip = true}) {
      today = DateTime(2027, 7, 3);
      return seed(chip: chip, lastEnd: DateTime(2026, 5, 16), laterStart: bled);
    }

    test('with the chip, names the day', () async {
      final vm = await seedBleed();
      expect(vm.bleedingCheckDay, bled);
      expect(vm.bleedingCheckText(bled), contains(day(bled)));
    });

    test('after spotting alone: no headline, and waits for a period', () async {
      final spotted = DateTime(2027, 7);
      today = DateTime(2027, 7, 3);
      final vm = await seed(
        lastEnd: DateTime(2026, 5, 16),
        laterLog: DailyLog(date: spotted, flow: FlowIntensity.spotting),
      );
      expect(vm.bleedingCheckDay, spotted);
      expect(vm.nextPeriodHeadline, isNull);
      expect(
        vm.howText(vm.prediction),
        'Predictions start again when you log your next period.',
      );
    });

    test('without the chip there is none', () async {
      final vm = await seedBleed(chip: false);
      expect(vm.bleedingCheckDay, isNull);
    });

    test('once hidden, it stays hidden, on the pod', () async {
      final vm = await seedBleed();
      await vm.hideBleedingCheck();
      expect(vm.bleedingCheckDay, isNull);
      expect(repo.data.bleedingCheckHidden, bled);
    });
  });
}
