// The whole app on a phone with no network: it opens on the copy of the
// data kept on the device, and catches the pod up when it can.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/export/pdf_report.dart';
import 'package:lilith/data/kept_views.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/data/pod/share_plan.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/data/setup_repository.dart';
import 'package:lilith/data/wearable/wearable_source.dart';
import 'package:lilith/domain/app_mode.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:lilith/domain/share.dart';
import 'package:lilith/main.dart';
import 'package:lilith/ui/components/app_menu.dart';
import 'package:lilith/ui/core/url_opener.dart';
import 'package:lilith/ui/login/login_screen.dart';
import 'package:lilith/ui/received/shared_person_screen.dart';
import 'package:lilith/ui/setup/setup_screen.dart';
import 'package:lilith/ui/shell/app_shell.dart';
import 'package:lilith/ui/shell/sync_notice.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_biometrics.dart';
import 'fakes/fake_browser_history.dart';
import 'fakes/fake_device_copy.dart';
import 'fakes/fake_notification_service.dart';
import 'fakes/fake_pod_service.dart';
import 'fakes/fake_pod_session_service.dart';
import 'fakes/fake_pod_setup_service.dart';
import 'fakes/fake_settings_store.dart';
import 'fakes/fake_share_reader.dart';
import 'fakes/fake_share_service.dart';

void main() {
  const codec = HealthDocumentCodec();
  const offline = PodUnavailableException('no network');
  final clock = DateTime(2026, 11, 26, 9);
  final data = HealthData.empty
      .withMode(AppMode.tracker)
      .withPeriod(PeriodEvent(startDate: DateTime(2026, 11, 20)));

  late FakePodSessionService auth;
  late FakePodSetupService podSetup;
  late FakePodService pod;
  late FakeSettingsStore store;
  late FakeDeviceCopy device;
  late FakeDeviceCopy shares;
  late FakeShareReader reader;
  late SessionRepository session;
  late PodSession me;
  final asked = <PodSession>[];
  const ana = 'https://pod.example/ana/profile/card#me';
  final anaRoot = Uri.parse('https://pod.example/ana/');
  final share = ReceivedShare(sharerWebId: ana, label: 'Ana', addedOn: clock);
  final theirs = HealthData.empty.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 11, 10)),
  );

  setUp(() {
    asked.clear();
    auth = FakePodSessionService();
    me = PodSession(webId: auth.webId, provider: PodProvider.unstableUnicorn);
    shares = FakeDeviceCopy();
    reader = FakeShareReader()..roots[ana] = anaRoot;
    reader.documents[SharePlan.forRecipient(auth.webId)
        .documentUrl(anaRoot)] = codec.encode(
      theirs,
    );
    podSetup = FakePodSetupService();
    pod = FakePodService(
      documents: {DataProtection.plain.documentPath: codec.encode(data)},
    );
    device = FakeDeviceCopy(
      DeviceDocument(content: codec.encode(data), unsent: false),
    );
    // What an earlier, connected run left on the phone.
    store = FakeSettingsStore()
      ..session = me
      ..protection = DataProtection.plain;
    session = SessionRepository(auth, store, remembersLogin: true);
  });

  void goOffline() {
    auth.failRestore = offline;
    podSetup.failInspect = offline;
    pod
      ..failReads = offline
      ..failWrites = offline;
  }

  void comeOnline() {
    auth
      ..failRestore = null
      ..restored = me;
    podSetup
      ..failInspect = null
      ..inspection = const PodInspection(
        plainDocumentExists: true,
        keysOnPod: false,
        keyOnDevice: false,
      );
    pod
      ..failReads = null
      ..failWrites = null;
  }

  LilithApp app() => LilithApp(
    session: session,
    setup: SetupRepository(podSetup, memory: store),
    podFor: (_) => pod,
    deviceCopyFor: (who) {
      asked.add(who);
      return device;
    },
    sharesCopyFor: (_) => shares,
    shareService: FakeShareService(),
    shareReader: reader,
    settings: store,
    biometrics: FakeBiometrics(),
    now: () => clock,
    notifications: FakeNotificationService(),
    wearable: const NoWearableSource(),
    openUrl: (_) async {},
    download: Downloader((_) async {}),
    shareFile: (_) async {},
    pdfReport: const PdfReport(),
    browserHistory: FakeBrowserHistory(),
  );

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await session.restore();
    await tester.pumpAndSettle();
    // The retry timer must not outlive the test.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  HealthData onPod() =>
      codec.decode(pod.documents[DataProtection.plain.documentPath]!);

  /// Following Ana, whose copy an earlier run fetched an hour ago.
  Future<void> followAna() async {
    final following = data.withMode(AppMode.partner).withReceived(share);
    device.stored = DeviceDocument(
      content: codec.encode(following),
      unsent: false,
    );
    pod.documents[DataProtection.plain.documentPath] = codec.encode(following);
    await DeviceKeptViews(shares).keep(
      ana,
      KeptView(
        content: codec.encode(theirs),
        fetchedAt: DateTime.now().subtract(const Duration(hours: 1)),
      ),
    );
  }

  group('a share someone gave', () {
    testWidgets('with no network, the person followed shows from the copy '
        'kept on the phone, with when it was fetched', (tester) async {
      await followAna();
      goOffline();
      reader.failRead = offline;
      await start(tester);
      expect(find.byKey(SharedPersonKeys.asOf), findsOneWidget);
      expect(find.byKey(SharedPersonKeys.failed), findsNothing);
    });

    testWidgets('when the network comes back, waiting a little brings their '
        'copy afresh', (tester) async {
      await followAna();
      goOffline();
      reader.failRead = offline;
      await start(tester);
      comeOnline();
      reader.failRead = null;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.byKey(SharedPersonKeys.asOf), findsNothing);
      expect(find.byKey(SharedPersonKeys.failed), findsNothing);
    });

    testWidgets('logging out locks the copy of shares too', (tester) async {
      comeOnline();
      await start(tester);
      await tester.tap(find.byKey(AppMenuKeys.button).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.logout)));
      await tester.pumpAndSettle();
      expect(shares.locks, 1);
    });
  });

  testWidgets('with no network the app opens on the data kept on the phone', (
    tester,
  ) async {
    goOffline();
    await start(tester);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(SetupScreen), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.textContaining('No network'), findsOneWidget);
    expect(asked, contains(me));
  });

  testWidgets('with a network nothing is said about syncing', (tester) async {
    comeOnline();
    await start(tester);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byKey(SyncNoticeKeys.message), findsNothing);
  });

  testWidgets('the provider is asked for the session before the pod is '
      'read', (tester) async {
    comeOnline();
    final order = <String>[];
    session.addListener(() {
      if (session.isConnected && !order.contains('connected')) {
        order.add('connected');
      }
    });
    pod.onRead = () => order.add('read');
    await start(tester);
    expect(order.first, 'connected');
    expect(order, contains('read'));
  });

  testWidgets('a session the provider no longer has asks for a sign-in, and '
      'the data still shows', (tester) async {
    comeOnline();
    auth.restored = null;
    pod.failReads = const PodNotLoggedInException();
    await start(tester);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.textContaining('Sign in again'), findsOneWidget);
  });

  testWidgets('when the network comes back, waiting a little catches the pod '
      'up', (tester) async {
    goOffline();
    device.stored = DeviceDocument(
      content: codec.encode(
        data.withPeriod(PeriodEvent(startDate: DateTime(2026, 10, 23))),
      ),
      unsent: true,
    );
    await start(tester);
    expect(find.textContaining('Saved on this phone'), findsOneWidget);
    expect(onPod().periods, hasLength(1));

    comeOnline();
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(onPod().periods, hasLength(2));
    expect(find.byKey(SyncNoticeKeys.message), findsNothing);
  });

  testWidgets('coming back to the app catches the pod up at once', (
    tester,
  ) async {
    goOffline();
    device.stored = DeviceDocument(
      content: codec.encode(
        data.withPeriod(PeriodEvent(startDate: DateTime(2026, 10, 23))),
      ),
      unsent: true,
    );
    await start(tester);
    comeOnline();
    // To the background and back, through every state on the way.
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
    expect(onPod().periods, hasLength(2));
  });

  testWidgets('logging out locks the copy: a plain pod’s is gone, and '
      'the phone forgets who it was', (tester) async {
    comeOnline();
    await start(tester);
    expect(device.locks, 0);
    await tester.tap(find.byKey(AppMenuKeys.button).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.logout)));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(device.locks, 1);
    expect(device.clears, 0);
    expect(device.stored, isNull);
    expect(store.session, isNull);
    expect(store.protection, isNull);
  });

  testWidgets('logging out leaves a copy under the security key on the '
      'phone', (tester) async {
    comeOnline();
    device.survivesSignOut = true;
    await start(tester);
    await tester.tap(find.byKey(AppMenuKeys.button).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.logout)));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(device.locks, 1);
    expect(device.stored, isNotNull);
  });

  testWidgets('logging out works with no network, and locks the copy '
      'too', (tester) async {
    goOffline();
    auth.failLogout = offline;
    await start(tester);
    await tester.tap(find.byKey(AppMenuKeys.button).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.logout)));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(device.locks, 1);
  });

  group('the security key reaches the copies of whoever is signed in', () {
    test('signed in: each of their copies is given it', () async {
      auth.restored = me;
      await session.restore();
      final handOn = securityKeyHandler(session, [
        (_) => device,
        (_) => shares,
      ]);
      await handOn('the key');
      expect(device.securityKeys, ['the key']);
      expect(shares.securityKeys, ['the key']);
    });

    test('the copies take it together, not one waiting for the '
        'other', () async {
      auth.restored = me;
      await session.restore();
      device.keyGate = Completer<void>();
      final done = securityKeyHandler(session, [(_) => device, (_) => shares])(
        'the key',
      );
      await pumpEventQueue();
      expect(shares.securityKeys, ['the key']);
      device.keyGate!.complete();
      await done;
    });

    test('nobody signed in: nothing happens', () async {
      final handOn = securityKeyHandler(session, [(_) => device]);
      await handOn('the key');
      expect(device.securityKeys, isEmpty);
    });

    test('where no copy is kept: nothing happens', () async {
      auth.restored = me;
      await session.restore();
      await securityKeyHandler(session, [(_) => null])('the key');
    });
  });

  group('one copy object per person', () {
    test('the same person gets the same one each time', () {
      var made = 0;
      final copyFor = oneCopyEach((who) {
        made++;
        return FakeDeviceCopy();
      });
      final first = copyFor(me);
      expect(copyFor(me), same(first));
      expect(made, 1);
      final someoneElse = PodSession(
        webId: 'https://other.example/#me',
        provider: PodProvider.unstableUnicorn,
      );
      expect(copyFor(someoneElse), isNot(same(first)));
      expect(made, 2);
    });

    test('where none is kept, none is made up', () {
      expect(oneCopyEach((_) => null)(me), isNull);
    });
  });
}
