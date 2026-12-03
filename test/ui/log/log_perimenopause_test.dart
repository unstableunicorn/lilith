import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_profile.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/ui/log/log_screen.dart';
import 'package:lilith/ui/log/log_view_model.dart';

import '../../fakes/fake_pod_service.dart';
import '../../fakes/fake_pod_session_service.dart';
import '../../fakes/fake_settings_store.dart';
import '../../harness.dart';

/// The GP note on the Log tab, for bleeding a year or more on.
void main() {
  final now = DateTime(2026, 6, 10, 9, 30);
  late HealthRepository health;

  Future<void> seed({bool chip = true}) async {
    health = HealthRepository(
      FakePodService(),
      protection: DataProtection.plain,
    );
    await health.load();
    await health.apply(
      (d) => d
          .withProfile(
            HealthProfile(
              conditions: {if (chip) ReproductiveCondition.perimenopause},
            ),
          )
          .withPeriod(
            PeriodEvent(
              startDate: DateTime(2025, 5, 1),
              endDate: DateTime(2025, 5, 5),
            ),
          ),
    );
  }

  group('LogViewModel', () {
    test('with the chip, bleeding a year on needs a check', () async {
      await seed();
      final vm = LogViewModel(health, now: () => now)
        ..setFlow(FlowIntensity.spotting);
      expect(vm.bleedingNeedsCheck, isTrue);
    });

    test('no flow chosen needs none', () async {
      await seed();
      final vm = LogViewModel(health, now: () => now);
      expect(vm.bleedingNeedsCheck, isFalse);
    });

    test('without the chip none', () async {
      await seed(chip: false);
      final vm = LogViewModel(health, now: () => now)
        ..setFlow(FlowIntensity.light);
      expect(vm.bleedingNeedsCheck, isFalse);
    });
  });

  testWidgets('choosing a flow a year on shows the note, accessibly', (
    tester,
  ) async {
    await seed();
    await tester.pumpWidget(
      harness(
        session: SessionRepository(
          FakePodSessionService(),
          FakeSettingsStore(),
        ),
        health: health,
        child: LogScreen(now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(LogKeys.bleedingCheck), findsNothing);
    await tester.tap(find.byKey(LogKeys.flow(FlowIntensity.light)));
    await tester.pumpAndSettle();
    expect(find.byKey(LogKeys.bleedingCheck), findsOneWidget);
    await expectAccessible(tester);
  });
}
