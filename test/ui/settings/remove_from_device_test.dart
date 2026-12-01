// Settings on a phone: logging out and taking the copy of the data off the
// phone for good, as before selling it or handing it on.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/kept_views.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/data/setup_repository.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:lilith/ui/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../fakes/fake_device_copy.dart';
import '../../fakes/fake_pod_service.dart';
import '../../fakes/fake_pod_session_service.dart';
import '../../fakes/fake_pod_setup_service.dart';
import '../../fakes/fake_settings_store.dart';
import '../../harness.dart';

void main() {
  const codec = HealthDocumentCodec();
  final data = HealthData.empty.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 5, 1)),
  );

  late FakePodService pod;
  late FakeDeviceCopy device;
  late FakeDeviceCopy shares;
  late FakePodSessionService auth;
  late SessionRepository session;

  setUp(() async {
    pod = FakePodService();
    shares = FakeDeviceCopy()..survivesSignOut = true;
    device = FakeDeviceCopy(
      DeviceDocument(content: codec.encode(data), unsent: false),
    )..survivesSignOut = true;
    auth = FakePodSessionService();
    final store = FakeSettingsStore()
      ..session = PodSession(
        webId: auth.webId,
        provider: PodProvider.unstableUnicorn,
      );
    session = SessionRepository(auth, store, remembersLogin: true);
    await session.restore();
  });

  Future<HealthRepository> pump(
    WidgetTester tester, {
    bool onPhone = true,
  }) async {
    final health = HealthRepository(
      pod,
      protection: DataProtection.plain,
      deviceCopy: onPhone ? device : null,
    );
    pod.documents[health.documentPath] = codec.encode(data);
    await health.load();
    tester.view.physicalSize = const Size(800, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider.value(
        value: SharesCopyFor((_) => onPhone ? shares : null),
        child: harness(
          session: session,
          setup: SetupRepository(FakePodSetupService()),
          health: health,
          child: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return health;
  }

  testWidgets('saying yes removes the copy of shares kept on the phone '
      'too', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsKeys.removeFromDevice));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SettingsKeys.removeConfirm));
    await tester.pumpAndSettle();
    expect(shares.clears, 1);
  });

  testWidgets('on a phone it is offered, and asks before doing it', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(SettingsKeys.removeFromDevice), findsOneWidget);
    await expectAccessible(tester);
    await tester.tap(find.byKey(SettingsKeys.removeFromDevice));
    await tester.pumpAndSettle();
    expect(find.byKey(SettingsKeys.removeConfirm), findsOneWidget);
    expect(device.clears, 0);
    expect(auth.logouts, 0);
    await expectAccessible(tester);
  });

  testWidgets('saying no leaves everything as it was', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsKeys.removeFromDevice));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SettingsKeys.removeCancel));
    await tester.pumpAndSettle();
    expect(device.clears, 0);
    expect(auth.logouts, 0);
    expect(device.stored, isNotNull);
    expect(session.session, isNotNull);
  });

  testWidgets('saying yes removes the copy and logs out', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsKeys.removeFromDevice));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SettingsKeys.removeConfirm));
    await tester.pumpAndSettle();
    expect(device.clears, 1);
    expect(device.stored, isNull);
    expect(auth.logouts, 1);
    expect(session.session, isNull);
  });

  testWidgets('with changes not on the pod yet, it says they will be lost', (
    tester,
  ) async {
    final health = await pump(tester);
    pod.failWrites = const PodUnavailableException('no network');
    await health.apply(
      (d) => d.withPeriod(PeriodEvent(startDate: DateTime(2026, 5, 29))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SettingsKeys.removeFromDevice));
    await tester.pumpAndSettle();
    expect(find.textContaining('not on your pod yet'), findsOneWidget);
  });

  testWidgets('with nothing owed, it says no such thing', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsKeys.removeFromDevice));
    await tester.pumpAndSettle();
    expect(find.textContaining('not on your pod yet'), findsNothing);
  });

  testWidgets('where no copy is kept, as on the web, it is not offered', (
    tester,
  ) async {
    await pump(tester, onPhone: false);
    expect(find.byKey(SettingsKeys.removeFromDevice), findsNothing);
  });
}
