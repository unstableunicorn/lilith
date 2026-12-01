// One person's shared view from the copy kept on the phone: what it says
// about when it was fetched, and how fetching again behaves.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/kept_views.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/share_plan.dart';
import 'package:lilith/data/received_share_repository.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:lilith/domain/share.dart';
import 'package:lilith/ui/received/received_view_model.dart';
import 'package:lilith/ui/received/shared_person_screen.dart';
import 'package:lilith/ui/received/shared_person_view_model.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/fake_device_copy.dart';
import '../../fakes/fake_pod_service.dart';
import '../../fakes/fake_pod_session_service.dart';
import '../../fakes/fake_settings_store.dart';
import '../../fakes/fake_share_reader.dart';
import '../../harness.dart';

void main() {
  const ana = 'https://pod.example/ana/profile/card#me';
  final anaRoot = Uri.parse('https://pod.example/ana/');
  const codec = HealthDocumentCodec();
  const offline = PodUnavailableException('no network');
  final fetchedAt = DateTime(2026, 6, 3, 9, 30);
  final today = DateTime(2026, 6, 4, 8);
  final theirs = HealthData.empty.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 5, 13)),
  );
  final share = ReceivedShare(
    sharerWebId: ana,
    label: 'Ana',
    addedOn: fetchedAt,
  );

  late FakePodSessionService auth;
  late SessionRepository session;
  late HealthRepository health;
  late FakeShareReader reader;
  late ReceivedShareRepository received;

  setUp(() async {
    auth = FakePodSessionService();
    session = SessionRepository(auth, FakeSettingsStore());
    health = HealthRepository(
      FakePodService(),
      protection: DataProtection.plain,
    );
    await health.load();
    await health.apply((d) => d.withReceived(share));
    reader = FakeShareReader()..roots[ana] = anaRoot;
    reader.documents[SharePlan.forRecipient(auth.webId)
        .documentUrl(anaRoot)] = codec.encode(
      theirs,
    );
    // What a run the day before fetched.
    final kept = DeviceKeptViews(FakeDeviceCopy());
    await kept.keep(
      ana,
      KeptView(content: codec.encode(theirs), fetchedAt: fetchedAt),
    );
    received = ReceivedShareRepository(
      health,
      reader,
      ownWebId: auth.webId,
      kept: kept,
      now: () => today,
    );
  });

  group('what the view of one person says', () {
    late SharedPersonViewModel vm;

    setUp(() => vm = SharedPersonViewModel(received, share, now: () => today));

    test('a fetch just now says nothing about when', () async {
      await vm.refresh();
      expect(vm.asOfText, isNull);
      expect(vm.isFetching, isFalse);
    });

    test('their pod out of reach: when the copy was fetched, and that their '
        'pod cannot be reached', () async {
      reader.failRead = offline;
      await vm.refresh();
      expect(vm.hasData, isTrue);
      expect(
        vm.asOfText,
        "As of 3 Jun, 09:30: can't reach Ana's pod right now",
      );
      expect(vm.isFetching, isFalse);
    });

    test('while the fetch is under way: when the copy was fetched, and that '
        'it is fetching', () async {
      reader.readGate = Completer<void>();
      final done = vm.refresh();
      await pumpEventQueue();
      expect(vm.asOfText, "As of 3 Jun, 09:30: fetching from Ana's pod…");
      expect(vm.isFetching, isTrue);
      reader.readGate!.complete();
      await done;
    });
  });

  group('the list of people who share says', () {
    late ReceivedViewModel vm;

    setUp(
      () => vm = ReceivedViewModel(
        received,
        ownWebId: auth.webId,
        now: () => today,
      ),
    );

    test('when the copy it shows was fetched, with their pod out of '
        'reach', () async {
      reader.failRead = offline;
      await vm.refreshAll();
      expect(vm.stateText(share), 'As of 3 Jun, 09:30');
    });

    test('that it is checking while the fetch is under way', () async {
      reader.readGate = Completer<void>();
      final done = vm.refreshAll();
      await pumpEventQueue();
      expect(vm.stateText(share), 'Checking…');
      reader.readGate!.complete();
      await done;
    });
  });

  group('the screen', () {
    Future<void> pump(WidgetTester tester, {bool settle = true}) async {
      tester.view.physicalSize = const Size(800, 2400);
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
          child: SharedPersonScreen(share: share, now: () => today),
        ),
      );
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump();
      }
    }

    testWidgets('their pod out of reach: the kept copy shows, with when it '
        'was fetched, accessibly', (tester) async {
      reader.failRead = offline;
      await pump(tester);
      expect(find.byKey(SharedPersonKeys.asOf), findsOneWidget);
      expect(find.byKey(SharedPersonKeys.prediction), findsOneWidget);
      await expectAccessible(tester);
    });

    testWidgets('trying again once their pod answers shows the fetch, and '
        'the line goes', (tester) async {
      reader.failRead = offline;
      await pump(tester);
      reader.failRead = null;
      await tester.tap(find.byKey(SharedPersonKeys.tryAgain));
      await tester.pumpAndSettle();
      expect(find.byKey(SharedPersonKeys.asOf), findsNothing);
      expect(find.byKey(SharedPersonKeys.prediction), findsOneWidget);
    });

    testWidgets('while the fetch is under way the kept copy shows, and '
        'fetching again waits for it', (tester) async {
      reader.readGate = Completer<void>();
      await pump(tester, settle: false);
      await tester.pump();
      expect(find.byKey(SharedPersonKeys.asOf), findsOneWidget);
      expect(find.byKey(SharedPersonKeys.prediction), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.byKey(SharedPersonKeys.tryAgain))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(SharedPersonKeys.refresh))
            .onPressed,
        isNull,
      );
      reader.readGate!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(SharedPersonKeys.asOf), findsNothing);
    });

    testWidgets('a fetch just now shows no line about when', (tester) async {
      await pump(tester);
      expect(find.byKey(SharedPersonKeys.prediction), findsOneWidget);
      expect(find.byKey(SharedPersonKeys.asOf), findsNothing);
    });
  });
}
