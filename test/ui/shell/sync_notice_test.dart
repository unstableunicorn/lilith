import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:lilith/ui/components/app_menu.dart';
import 'package:lilith/ui/shell/sync_notice.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/fake_device_copy.dart';
import '../../fakes/fake_pod_service.dart';
import '../../fakes/fake_pod_session_service.dart';
import '../../fakes/fake_settings_store.dart';
import '../../harness.dart';

void main() {
  const codec = HealthDocumentCodec();
  const offline = PodUnavailableException('no network');
  final data = HealthData.empty.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 5, 1)),
  );
  HealthData change(HealthData d) =>
      d.withPeriod(PeriodEvent(startDate: DateTime(2026, 5, 29)));

  late FakePodService pod;
  late FakeDeviceCopy device;
  late FakePodSessionService auth;
  late FakeSettingsStore settings;
  late SessionRepository session;
  late HealthRepository health;

  setUp(() async {
    pod = FakePodService();
    device = FakeDeviceCopy(
      DeviceDocument(content: codec.encode(data), unsent: false),
    );
    auth = FakePodSessionService();
    settings = FakeSettingsStore()
      ..session = PodSession(
        webId: auth.webId,
        provider: PodProvider.unstableUnicorn,
      );
    session = SessionRepository(auth, settings, remembersLogin: true);
    await session.restore();
    health = HealthRepository(
      pod,
      protection: DataProtection.plain,
      deviceCopy: device,
    );
    pod.documents[health.documentPath] = codec.encode(data);
  });

  Future<void> pump(WidgetTester tester, {Widget? child}) async {
    await tester.pumpWidget(
      harness(
        session: session,
        health: health,
        child: child ?? const Scaffold(bottomNavigationBar: SyncNotice()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('in step with the pod, it shows nothing', (tester) async {
    await health.load();
    await pump(tester);
    expect(find.byKey(SyncNoticeKeys.message), findsNothing);
    expect(find.byKey(SyncNoticeKeys.action), findsNothing);
  });

  testWidgets('changes made with no network show as saved on the phone, and '
      '"Try now" sends them', (tester) async {
    await health.load();
    pod.failWrites = offline;
    await health.apply(change);
    await pump(tester);
    expect(find.textContaining('Saved on this phone'), findsOneWidget);
    await expectAccessible(tester);

    pod.failWrites = null;
    await tester.tap(find.byKey(SyncNoticeKeys.action));
    await tester.pumpAndSettle();
    expect(codec.decode(pod.documents[health.documentPath]!), change(data));
    expect(find.byKey(SyncNoticeKeys.message), findsNothing);
  });

  testWidgets('started with no network, it says the data is the copy', (
    tester,
  ) async {
    pod.failReads = offline;
    await health.load();
    await pump(tester);
    expect(find.textContaining('No network'), findsOneWidget);
    expect(find.text('Try now'), findsOneWidget);
  });

  testWidgets('a lost session offers "Sign in", which signs in at the same '
      'provider and then sends', (tester) async {
    await health.load();
    pod.failWrites = const PodNotLoggedInException();
    await health.apply(change);
    await pump(tester);
    expect(find.textContaining('Sign in again'), findsOneWidget);

    pod.failWrites = null;
    await tester.tap(find.byKey(SyncNoticeKeys.action));
    await tester.pumpAndSettle();
    expect(auth.logins, [PodProvider.unstableUnicorn]);
    expect(codec.decode(pod.documents[health.documentPath]!), change(data));
    expect(find.byKey(SyncNoticeKeys.message), findsNothing);
  });

  testWidgets('a sign-in that fails leaves the notice and the changes', (
    tester,
  ) async {
    await health.load();
    pod.failWrites = const PodNotLoggedInException();
    await health.apply(change);
    await pump(tester);
    auth.failLogin = const PodLoginCancelledException();
    await tester.tap(find.byKey(SyncNoticeKeys.action));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Sign in again'), findsOneWidget);
    expect(health.hasUnsent, isTrue);
  });

  testWidgets('it reads well in the dark and at large text', (tester) async {
    pod.failReads = offline;
    await health.load();
    await tester.pumpWidget(
      harness(
        session: session,
        health: health,
        brightness: Brightness.dark,
        child: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(bottomNavigationBar: SyncNotice()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectAccessible(tester);
  });

  group('logging out with changes not on the pod yet', () {
    Future<void> openMenuAndLogOut(WidgetTester tester) async {
      await health.load();
      pod.failWrites = offline;
      await health.apply(change);
      await pump(
        tester,
        child: Scaffold(
          appBar: AppBar(actions: const [AppMenu(offerAndroidApp: false)]),
        ),
      );
      await tester.tap(find.byKey(AppMenuKeys.button));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.logout)));
      await tester.pumpAndSettle();
    }

    testWidgets('asks first, saying they would be lost', (tester) async {
      await openMenuAndLogOut(tester);
      expect(auth.logouts, 0);
      expect(find.textContaining('not on your pod yet'), findsOneWidget);
      await expectAccessible(tester);
    });

    testWidgets('"Stay logged in" keeps everything', (tester) async {
      await openMenuAndLogOut(tester);
      await tester.tap(find.byKey(AppMenuKeys.stay));
      await tester.pumpAndSettle();
      expect(auth.logouts, 0);
      expect(session.session, isNotNull);
      expect(health.hasUnsent, isTrue);
    });

    testWidgets('"Log out and lose them" logs out', (tester) async {
      await openMenuAndLogOut(tester);
      await tester.tap(find.byKey(AppMenuKeys.discard));
      await tester.pumpAndSettle();
      expect(auth.logouts, 1);
      expect(session.session, isNull);
    });
  });

  testWidgets('logging out with changes owed asks nothing when the copy is '
      'kept on the phone for the next sign-in', (tester) async {
    device.survivesSignOut = true;
    await health.load();
    pod.failWrites = offline;
    await health.apply(change);
    await pump(
      tester,
      child: Scaffold(
        appBar: AppBar(actions: const [AppMenu(offerAndroidApp: false)]),
      ),
    );
    await tester.tap(find.byKey(AppMenuKeys.button));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.logout)));
    await tester.pumpAndSettle();
    expect(find.byKey(AppMenuKeys.stay), findsNothing);
    expect(auth.logouts, 1);
  });

  testWidgets('logging out with nothing owed asks nothing', (tester) async {
    await health.load();
    await pump(
      tester,
      child: Scaffold(
        appBar: AppBar(actions: const [AppMenu(offerAndroidApp: false)]),
      ),
    );
    await tester.tap(find.byKey(AppMenuKeys.button));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.logout)));
    await tester.pumpAndSettle();
    expect(auth.logouts, 1);
  });
}
