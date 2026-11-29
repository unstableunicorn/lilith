// The repository with a copy of the data on the device: the app works from
// the copy when the pod cannot be reached, and sends what it owes later.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';

import '../fakes/fake_device_copy.dart';
import '../fakes/fake_pod_service.dart';

void main() {
  const codec = HealthDocumentCodec();
  const offline = PodUnavailableException('no network');
  final onDevice = HealthData.empty.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 5, 1)),
  );
  final onPod = onDevice.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 5, 29)),
  );
  HealthData change(HealthData d) =>
      d.withPeriod(PeriodEvent(startDate: DateTime(2026, 6, 26)));

  late FakePodService pod;
  late FakeDeviceCopy device;
  late HealthRepository repo;

  setUp(() {
    pod = FakePodService();
    device = FakeDeviceCopy();
    repo = HealthRepository(
      pod,
      protection: DataProtection.encrypted,
      deviceCopy: device,
    );
  });

  void keep(HealthData data, {bool unsent = false}) => device.stored =
      DeviceDocument(content: codec.encode(data), unsent: unsent);

  HealthData? podData() => switch (pod.documents[repo.documentPath]) {
    final String content => codec.decode(content),
    null => null,
  };

  group('starting', () {
    test('with no network, the copy on the device is the data', () async {
      keep(onDevice);
      pod.failReads = offline;
      await repo.load();
      expect(repo.isLoaded, isTrue);
      expect(repo.data, onDevice);
      expect(repo.error, isNull);
      expect(repo.blockedBy, SyncBlock.network);
      expect(repo.hasUnsent, isFalse);
    });

    test('the copy shows at once, before the pod has answered', () async {
      keep(onDevice);
      pod.documents[repo.documentPath] = codec.encode(onPod);
      final seen = <HealthData>[];
      repo.addListener(() {
        if (repo.isLoaded) seen.add(repo.data);
      });
      await repo.load();
      expect(seen.first, onDevice);
      expect(seen.last, onPod);
    });

    test(
      'with a network, the pod wins and the copy is brought up to date',
      () async {
        keep(onDevice);
        pod.documents[repo.documentPath] = codec.encode(onPod);
        await repo.load();
        expect(repo.data, onPod);
        expect(codec.decode(device.stored!.content), onPod);
        expect(device.stored!.unsent, isFalse);
        expect(repo.blockedBy, isNull);
      },
    );

    test('the first load ever keeps a copy', () async {
      pod.documents[repo.documentPath] = codec.encode(onPod);
      await repo.load();
      expect(codec.decode(device.stored!.content), onPod);
      expect(device.stored!.unsent, isFalse);
    });

    test('with no copy and no network, it fails as before', () async {
      pod.failReads = offline;
      await repo.load();
      expect(repo.isLoaded, isFalse);
      expect(repo.error, RepositoryError.loadFailed);
    });

    test('a copy that cannot be opened is passed over for the pod', () async {
      device.failReads = true;
      pod.documents[repo.documentPath] = codec.encode(onPod);
      await repo.load();
      expect(repo.data, onPod);
      expect(repo.error, isNull);
    });

    test('a copy that is not a document is passed over too', () async {
      device.stored = const DeviceDocument(content: 'not json', unsent: true);
      pod.documents[repo.documentPath] = codec.encode(onPod);
      await repo.load();
      expect(repo.data, onPod);
      expect(repo.hasUnsent, isFalse);
    });

    test(
      'a lost session leaves the copy usable and asks for a sign-in',
      () async {
        keep(onDevice);
        pod.failReads = const PodNotLoggedInException();
        await repo.load();
        expect(repo.data, onDevice);
        expect(repo.error, isNull);
        expect(repo.blockedBy, SyncBlock.signIn);
      },
    );

    test('changes not yet sent go to the pod once it answers', () async {
      keep(onDevice, unsent: true);
      pod.documents[repo.documentPath] = codec.encode(HealthData.empty);
      await repo.load();
      expect(repo.data, onDevice);
      expect(podData(), onDevice);
      expect(repo.hasUnsent, isFalse);
      expect(device.stored!.unsent, isFalse);
    });

    test('changes not yet sent stay on the device while there is no '
        'network', () async {
      keep(onDevice, unsent: true);
      pod.failReads = offline;
      pod.failWrites = offline;
      await repo.load();
      expect(repo.data, onDevice);
      expect(repo.hasUnsent, isTrue);
      expect(repo.blockedBy, SyncBlock.network);
      expect(pod.writes, 0);
    });

    test(
      'unsent changes never overwrite a document from a newer app',
      () async {
        keep(onDevice, unsent: true);
        const newer = '{"version": 99999}';
        pod.documents[repo.documentPath] = newer;
        await repo.load();
        expect(pod.documents[repo.documentPath], newer);
        expect(repo.error, RepositoryError.newerVersion);
        expect(repo.data, onDevice);
        expect(repo.hasUnsent, isTrue);
      },
    );
  });

  group('changing', () {
    setUp(() async {
      pod.documents[repo.documentPath] = codec.encode(onDevice);
      await repo.load();
    });

    test('with a network, the pod and the copy both get the change', () async {
      await repo.apply(change);
      expect(podData(), change(onDevice));
      expect(codec.decode(device.stored!.content), change(onDevice));
      expect(repo.hasUnsent, isFalse);
      expect(device.stored!.unsent, isFalse);
    });

    test('with no network, the change is kept on the device and is no '
        'error', () async {
      pod.failWrites = offline;
      await repo.apply(change);
      expect(repo.data, change(onDevice));
      expect(repo.error, isNull);
      expect(repo.hasUnsent, isTrue);
      expect(repo.blockedBy, SyncBlock.network);
      expect(codec.decode(device.stored!.content), change(onDevice));
      expect(device.stored!.unsent, isTrue);
    });

    test('the change is on the device before the pod is tried', () async {
      final copies = <bool>[];
      pod.onWrite = () => copies.add(device.stored!.unsent);
      await repo.apply(change);
      expect(copies, [true]);
    });

    test('a lost session keeps the change and asks for a sign-in', () async {
      pod.failWrites = const PodNotLoggedInException();
      await repo.apply(change);
      expect(repo.error, isNull);
      expect(repo.hasUnsent, isTrue);
      expect(repo.blockedBy, SyncBlock.signIn);
    });

    test('a pod that refuses the write is still an error', () async {
      pod.failWrites = const PodAccessException('forbidden');
      await repo.apply(change);
      expect(repo.error, RepositoryError.saveFailed);
      expect(repo.hasUnsent, isTrue);
    });

    test('a second change while the first is unsent keeps both', () async {
      pod.failWrites = offline;
      await repo.apply(change);
      await repo.apply(
        (d) => d.withPeriod(PeriodEvent(startDate: DateTime(2026, 7, 24))),
      );
      expect(repo.data.periods, hasLength(3));
      expect(codec.decode(device.stored!.content), repo.data);
      expect(device.stored!.unsent, isTrue);
    });
  });

  group('sync', () {
    setUp(() async {
      pod.documents[repo.documentPath] = codec.encode(onDevice);
      await repo.load();
    });

    test('sends what is unsent when the network is back', () async {
      pod.failWrites = offline;
      await repo.apply(change);
      pod.failWrites = null;
      await repo.sync();
      expect(podData(), change(onDevice));
      expect(repo.hasUnsent, isFalse);
      expect(repo.blockedBy, isNull);
      expect(device.stored!.unsent, isFalse);
    });

    test('still no network: nothing changes and nothing is lost', () async {
      pod.failWrites = offline;
      await repo.apply(change);
      await repo.sync();
      expect(repo.hasUnsent, isTrue);
      expect(repo.blockedBy, SyncBlock.network);
      expect(repo.data, change(onDevice));
    });

    test('with nothing unsent and nothing wrong, it does not touch the '
        'pod', () async {
      final reads = pod.reads;
      await repo.sync();
      expect(pod.writes, 0);
      expect(pod.reads, reads);
    });

    test('says it is sending while it sends', () async {
      pod.failWrites = offline;
      await repo.apply(change);
      pod.failWrites = null;
      final seen = <bool>[];
      repo.addListener(() => seen.add(repo.isSending));
      await repo.sync();
      expect(seen, contains(true));
      expect(repo.isSending, isFalse);
    });

    test('two calls at once send once', () async {
      pod.failWrites = offline;
      await repo.apply(change);
      pod.failWrites = null;
      final writes = pod.writes;
      await Future.wait([repo.sync(), repo.sync()]);
      expect(pod.writes, writes + 1);
    });

    test('after starting from the copy alone, it reads the pod when it '
        'can', () async {
      final fresh = HealthRepository(
        pod,
        protection: DataProtection.encrypted,
        deviceCopy: device,
      );
      pod.failReads = offline;
      await fresh.load();
      expect(fresh.blockedBy, SyncBlock.network);
      pod
        ..failReads = null
        ..documents[fresh.documentPath] = codec.encode(onPod);
      await fresh.sync();
      expect(fresh.data, onPod);
      expect(fresh.blockedBy, isNull);
    });
  });

  group('connecting to the provider first', () {
    SyncBlock? answer;
    late int asked;

    setUp(() {
      answer = null;
      asked = 0;
      repo = HealthRepository(
        pod,
        protection: DataProtection.encrypted,
        deviceCopy: device,
        connect: () async {
          asked++;
          return answer;
        },
      );
      keep(onDevice);
      pod.documents[repo.documentPath] = codec.encode(onPod);
    });

    test('connected: the pod is read', () async {
      await repo.load();
      expect(asked, 1);
      expect(repo.data, onPod);
    });

    test('no network: the pod is not tried, the copy is the data', () async {
      answer = SyncBlock.network;
      await repo.load();
      expect(pod.reads, 0);
      expect(repo.data, onDevice);
      expect(repo.blockedBy, SyncBlock.network);
      expect(repo.error, isNull);
    });

    test('no session: the pod is not tried, a sign-in is asked for', () async {
      answer = SyncBlock.signIn;
      await repo.load();
      expect(pod.reads, 0);
      expect(repo.data, onDevice);
      expect(repo.blockedBy, SyncBlock.signIn);
    });

    test('the copy shows before the provider has answered', () async {
      final gate = Completer<void>();
      repo = HealthRepository(
        pod,
        protection: DataProtection.encrypted,
        deviceCopy: device,
        connect: () async {
          await gate.future;
          return null;
        },
      );
      final loading = repo.load();
      await pumpEventQueue();
      expect(repo.isLoaded, isTrue);
      expect(repo.data, onDevice);
      gate.complete();
      await loading;
      expect(repo.data, onPod);
    });

    test('a change with no network is kept and not sent', () async {
      await repo.load();
      answer = SyncBlock.network;
      await repo.apply(change);
      expect(pod.writes, 0);
      expect(repo.hasUnsent, isTrue);
      expect(repo.blockedBy, SyncBlock.network);
      answer = null;
      await repo.sync();
      expect(podData(), change(onPod));
      expect(repo.hasUnsent, isFalse);
    });

    test('with no copy, no network is the load failing', () async {
      device.stored = null;
      answer = SyncBlock.network;
      await repo.load();
      expect(repo.isLoaded, isFalse);
      expect(repo.error, RepositoryError.loadFailed);
    });

    test('with no copy, no session is not being logged in', () async {
      device.stored = null;
      answer = SyncBlock.signIn;
      await repo.load();
      expect(repo.error, RepositoryError.notLoggedIn);
    });
  });

  group('without a device copy', () {
    setUp(() {
      repo = HealthRepository(pod, protection: DataProtection.encrypted);
    });

    test('a failed write is the error it always was', () async {
      await repo.load();
      pod.failWrites = offline;
      await repo.apply(change);
      expect(repo.error, RepositoryError.saveFailed);
      expect(repo.hasUnsent, isFalse);
      expect(repo.blockedBy, isNull);
    });
  });
}
