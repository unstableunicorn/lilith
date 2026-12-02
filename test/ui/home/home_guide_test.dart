// The set-up guide on Today: a card that opens Help, shown until put away,
// and put away on every device at once.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/received_share_repository.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:lilith/ui/help/help_screen.dart';
import 'package:lilith/ui/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/fake_pod_service.dart';
import '../../fakes/fake_pod_session_service.dart';
import '../../fakes/fake_settings_store.dart';
import '../../fakes/fake_share_reader.dart';
import '../../harness.dart';

void main() {
  final today = DateTime(2026, 6, 10);
  late FakePodSessionService auth;
  late SessionRepository session;
  late FakePodService pod;
  late HealthRepository health;
  late ReceivedShareRepository received;

  setUp(() {
    auth = FakePodSessionService();
    session = SessionRepository(auth, FakeSettingsStore());
    pod = FakePodService();
    health = HealthRepository(pod, protection: DataProtection.plain);
    received = ReceivedShareRepository(
      health,
      FakeShareReader(),
      ownWebId: auth.webId,
      settings: FakeSettingsStore(),
    );
  });

  // The wait indicator animates forever, so a test that expects it cannot
  // settle.
  Future<void> pump(WidgetTester tester, {bool settle = true}) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await session.login(
      PodProvider.unstableUnicorn,
      tester.element(find.byType(SizedBox)),
    );
    await tester.pumpWidget(
      harness(
        session: session,
        health: health,
        received: received,
        child: HomeScreen(now: () => today),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  testWidgets('it waits for the data, as nothing is known before', (
    tester,
  ) async {
    await pump(tester, settle: false);
    expect(find.byKey(HomeKeys.loading), findsOneWidget);
    expect(find.byKey(HomeKeys.guide), findsNothing);
  });

  testWidgets('put away on another device, it is not shown here', (
    tester,
  ) async {
    pod.documents[health.documentPath] = const HealthDocumentCodec().encode(
      HealthData.empty.withGuideDismissed(),
    );
    await health.load();
    await pump(tester);
    expect(find.byKey(HomeKeys.noData), findsOneWidget);
    expect(find.byKey(HomeKeys.guide), findsNothing);
  });

  group('once loaded', () {
    setUp(() => health.load());

    testWidgets('it shows until put away', (tester) async {
      await pump(tester);
      expect(find.byKey(HomeKeys.guide), findsOneWidget);
      await expectAccessible(tester);
    });

    testWidgets('it opens Help, and is still there after', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(HomeKeys.openGuide));
      await tester.pumpAndSettle();
      expect(find.byType(HelpScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(HomeKeys.guide), findsOneWidget);
    });

    testWidgets('put away, it goes, and the pod keeps that', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(HomeKeys.dismissGuide));
      await tester.pumpAndSettle();
      expect(find.byKey(HomeKeys.guide), findsNothing);
      expect(
        pod.documents[health.documentPath],
        contains('"guideDismissed":true'),
      );
    });
  });
}
