// What keeps trying to bring the pod up to date while the app is open.
// Widget tests only for their clock: time passes when the test says so.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/sync_driver.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';

import '../fakes/fake_device_copy.dart';
import '../fakes/fake_pod_service.dart';

void main() {
  const codec = HealthDocumentCodec();
  const offline = PodUnavailableException('no network');
  const every = Duration(seconds: 30);
  final data = HealthData.empty.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 5, 1)),
  );
  HealthData change(HealthData d) =>
      d.withPeriod(PeriodEvent(startDate: DateTime(2026, 5, 29)));

  late FakePodService pod;
  late HealthRepository repo;
  late SyncDriver driver;

  Future<void> start(WidgetTester tester, {bool online = true}) async {
    pod = FakePodService();
    repo = HealthRepository(
      pod,
      protection: DataProtection.plain,
      deviceCopy: FakeDeviceCopy(
        DeviceDocument(content: codec.encode(data), unsent: false),
      ),
    );
    pod.documents[repo.documentPath] = codec.encode(data);
    if (!online) pod.failReads = offline;
    await repo.load();
    driver = SyncDriver(repo, every: every);
    addTearDown(driver.dispose);
  }

  testWidgets('with nothing owed it leaves the pod alone', (tester) async {
    await start(tester);
    final reads = pod.reads;
    await tester.pump(every * 5);
    expect(pod.reads, reads);
    expect(pod.writes, 0);
  });

  testWidgets('a change that could not be sent is tried again, and again, '
      'until it goes', (tester) async {
    await start(tester);
    pod.failWrites = offline;
    await repo.apply(change);
    expect(pod.writes, 1);
    await tester.pump(every);
    expect(pod.writes, 2);
    await tester.pump(every);
    expect(pod.writes, 3);

    pod.failWrites = null;
    await tester.pump(every);
    expect(repo.hasUnsent, isFalse);
    final writes = pod.writes;
    await tester.pump(every * 5);
    expect(pod.writes, writes, reason: 'nothing more is owed');
  });

  testWidgets('it does not try sooner than its interval', (tester) async {
    await start(tester);
    pod.failWrites = offline;
    await repo.apply(change);
    await tester.pump(every - const Duration(seconds: 1));
    expect(pod.writes, 1);
  });

  testWidgets('a start without the pod reads it once it answers', (
    tester,
  ) async {
    await start(tester, online: false);
    expect(repo.blockedBy, SyncBlock.network);
    pod.failReads = null;
    await tester.pump(every);
    expect(repo.blockedBy, isNull);
  });

  testWidgets('coming back to the app tries at once', (tester) async {
    await start(tester);
    pod.failWrites = offline;
    await repo.apply(change);
    pod.failWrites = null;
    driver.resumed();
    await tester.pump();
    expect(repo.hasUnsent, isFalse);
  });

  testWidgets('coming back with nothing owed does nothing', (tester) async {
    await start(tester);
    final reads = pod.reads;
    driver.resumed();
    await tester.pump();
    expect(pod.reads, reads);
    expect(pod.writes, 0);
  });

  testWidgets('a lost session is not hammered: only a sign-in helps', (
    tester,
  ) async {
    await start(tester);
    pod.failWrites = const PodNotLoggedInException();
    await repo.apply(change);
    final writes = pod.writes;
    await tester.pump(every * 5);
    expect(pod.writes, writes);
  });

  testWidgets('once stopped it tries no more', (tester) async {
    await start(tester);
    pod.failWrites = offline;
    await repo.apply(change);
    driver.dispose();
    await tester.pump(every * 5);
    expect(pod.writes, 1);
  });
}
