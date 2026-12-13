import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/domain/cycle_predictor.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/ui/home/home_view_model.dart';

import '../../fakes/fake_pod_service.dart';

/// How Today explains a prediction made without any cycle to go on.
void main() {
  final today = DateTime(2026, 6, 10);

  Future<HomeViewModel> seed(List<DateTime> starts) async {
    final repo = HealthRepository(
      FakePodService(),
      protection: DataProtection.plain,
    );
    await repo.load();
    await repo.apply((d) {
      var next = d;
      for (final s in starts) {
        next = next.withPeriod(PeriodEvent(startDate: s));
      }
      return next;
    });
    return HomeViewModel(repo, now: () => today);
  }

  test('one period: says only one is logged', () async {
    final vm = await seed([DateTime(2026, 6)]);
    expect(vm.prediction.cycleCount, 0);
    expect(vm.howText(vm.prediction), contains('Only one period'));
  });

  test('two periods too far apart to count: does not say only one is '
      'logged', () async {
    final vm = await seed([DateTime(2026, 1, 20), DateTime(2026, 6)]);
    expect(vm.prediction.method, PredictionMethod.cycleAverage);
    expect(vm.prediction.cycleCount, 0);
    final how = vm.howText(vm.prediction);
    expect(how, isNot(contains('Only one period')));
    expect(how, contains('${CyclePredictor.defaultCycleLength}-day'));
  });
}
