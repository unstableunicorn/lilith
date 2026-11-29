// The repository when another device has changed the pod's document: it
// reads before it writes, and merges instead of replacing.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';

import '../fakes/fake_device_copy.dart';
import '../fakes/fake_pod_service.dart';

void main() {
  const codec = HealthDocumentCodec();
  const offline = PodUnavailableException('no network');
  const path = 'cycle_data.json';
  final day1 = DateTime(2026, 11, 1);
  final day2 = DateTime(2026, 11, 2);
  final day3 = DateTime(2026, 11, 3);
  final start = HealthData.empty
      .withPeriod(PeriodEvent(startDate: day1))
      .withDailyLog(DailyLog(date: day1, note: 'as it was'));

  late FakePodService pod;
  late FakeDeviceCopy device;
  late DateTime clock;

  HealthRepository repoWith({bool copy = true}) => HealthRepository(
    pod,
    protection: DataProtection.plain,
    deviceCopy: copy ? device : null,
    now: () => clock,
  );

  setUp(() {
    clock = DateTime.utc(2026, 11, 29, 12);
    pod = FakePodService(documents: {path: codec.encode(start)});
    device = FakeDeviceCopy();
  });

  HealthData onPod() => codec.decode(pod.documents[path]!);

  /// What another device does: it changes the pod's document directly.
  void elsewhere(HealthData Function(HealthData) change, {DateTime? at}) {
    final before = onPod();
    final after = change(before);
    pod.documents[path] = codec.encode(
      after,
      edits: at == null
          ? codec.decodeEdits(pod.documents[path]!)
          : codec.stamp(
              before: before,
              after: after,
              edits: codec.decodeEdits(pod.documents[path]!),
              at: at,
            ),
    );
  }

  HealthData addDay2(HealthData d) =>
      d.withDailyLog(DailyLog(date: day2, note: 'here'));
  HealthData addDay3(HealthData d) =>
      d.withDailyLog(DailyLog(date: day3, note: 'there'));

  for (final copy in [false, true]) {
    group(copy ? 'on a phone' : 'on the web', () {
      late HealthRepository repo;

      setUp(() async {
        repo = repoWith(copy: copy);
        await repo.load();
      });

      test('a save keeps what another device added meanwhile', () async {
        elsewhere(addDay3);
        await repo.apply(addDay2);
        expect(onPod().dailyLogs.map((l) => l.date), [day1, day2, day3]);
        expect(repo.data, onPod());
        expect(repo.error, isNull);
      });

      test('a save takes a deletion made on another device', () async {
        elsewhere((d) => d.withoutPeriod(day1));
        await repo.apply(addDay2);
        expect(onPod().periods, isEmpty);
        expect(repo.data.periods, isEmpty);
        expect(repo.data.dailyLogs, hasLength(2));
      });

      test('the pod is read before it is written', () async {
        final order = <String>[];
        pod
          ..onRead = (() => order.add('read'))
          ..onWrite = () => order.add('write');
        await repo.apply(addDay2);
        expect(order, ['read', 'write']);
      });

      test('the same day changed on both: the later change is kept', () async {
        elsewhere(
          (d) => d.withDailyLog(DailyLog(date: day1, note: 'there, later')),
          at: clock.add(const Duration(hours: 1)),
        );
        await repo.apply(
          (d) => d.withDailyLog(DailyLog(date: day1, note: 'here, earlier')),
        );
        expect(onPod().dailyLogs.single.note, 'there, later');
        expect(repo.data.dailyLogs.single.note, 'there, later');
      });

      test(
        'the same day changed on both: this one when it is the later',
        () async {
          elsewhere(
            (d) => d.withDailyLog(DailyLog(date: day1, note: 'there, earlier')),
            at: clock.subtract(const Duration(hours: 1)),
          );
          await repo.apply(
            (d) => d.withDailyLog(DailyLog(date: day1, note: 'here, later')),
          );
          expect(onPod().dailyLogs.single.note, 'here, later');
        },
      );

      test('when each change was made goes into the document', () async {
        await repo.apply(addDay2);
        final edits = codec.decodeEdits(pod.documents[path]!);
        expect(edits.values, [clock]);
        clock = clock.add(const Duration(minutes: 5));
        await repo.apply(addDay3);
        expect(codec.decodeEdits(pod.documents[path]!).values.toSet(), {
          clock.subtract(const Duration(minutes: 5)),
          clock,
        });
      });

      test('a document from a newer app is never written over', () async {
        const newer = '{"version": 99999}';
        pod.documents[path] = newer;
        await repo.apply(addDay2);
        expect(pod.documents[path], newer);
        expect(pod.writes, 0);
        expect(repo.error, RepositoryError.newerVersion);
        expect(repo.data, addDay2(start), reason: 'the change is not lost');
      });

      test(
        'a document that has become unreadable is not written over',
        () async {
          pod.documents[path] = 'not json';
          await repo.apply(addDay2);
          expect(pod.documents[path], 'not json');
          expect(repo.error, RepositoryError.malformed);
        },
      );

      test('a pod with no document at all gets this one whole, not an '
          'empty one', () async {
        pod.documents.remove(path);
        await repo.apply(addDay2);
        expect(onPod(), addDay2(start));
        expect(repo.data, addDay2(start));
      });

      test('a change made while one is being sent is sent too', () async {
        var again = true;
        Future<void>? second;
        pod.onWrite = () {
          if (!again) return;
          again = false;
          second = repo.apply(addDay3);
        };
        await repo.apply(addDay2);
        await second;
        expect(onPod().dailyLogs.map((l) => l.date), [day1, day2, day3]);
        expect(repo.data, onPod());
        expect(repo.hasUnsent, isFalse);
      });
    });
  }

  group('on a phone, after time with no network', () {
    late HealthRepository repo;

    setUp(() async {
      repo = repoWith();
      await repo.load();
      pod.failWrites = offline;
    });

    test(
      'what both devices did meanwhile is all there after catching up',
      () async {
        await repo.apply(addDay2);
        elsewhere(addDay3);
        pod.failWrites = null;
        await repo.sync();
        expect(onPod().dailyLogs.map((l) => l.date), [day1, day2, day3]);
        expect(repo.data, onPod());
        expect(repo.hasUnsent, isFalse);
      },
    );

    test('the copy remembers what the pod last had, while changes are '
        'owed', () async {
      await repo.apply(addDay2);
      expect(device.stored!.unsent, isTrue);
      expect(codec.decode(device.stored!.base!), start);
      pod.failWrites = null;
      await repo.sync();
      expect(device.stored!.base, isNull, reason: 'in step: the copy is it');
    });

    test(
      'something deleted on the phone stays deleted across a restart',
      () async {
        await repo.apply((d) => d.withoutPeriod(day1));
        elsewhere(addDay3);
        // The app is closed and opened again, with a network this time.
        pod.failWrites = null;
        final restarted = repoWith();
        await restarted.load();
        expect(onPod().periods, isEmpty);
        expect(onPod().dailyLogs.map((l) => l.date), [day1, day3]);
        expect(restarted.data, onPod());
      },
    );

    test('when each offline change was made survives a restart', () async {
      await repo.apply(
        (d) => d.withDailyLog(DailyLog(date: day1, note: 'here, earlier')),
      );
      elsewhere(
        (d) => d.withDailyLog(DailyLog(date: day1, note: 'there, later')),
        at: clock.add(const Duration(hours: 1)),
      );
      pod.failWrites = null;
      clock = clock.add(const Duration(hours: 2));
      final restarted = repoWith();
      await restarted.load();
      expect(onPod().dailyLogs.single.note, 'there, later');
    });

    test('a copy from before this could merge is sent without losing what '
        'the pod has', () async {
      // An earlier version kept no record of what the pod last had.
      device.stored = DeviceDocument(
        content: codec.encode(addDay2(start)),
        unsent: true,
      );
      elsewhere(addDay3);
      pod.failWrites = null;
      final restarted = repoWith();
      await restarted.load();
      expect(onPod().dailyLogs.map((l) => l.date), [day1, day2, day3]);
      expect(onPod().periods, hasLength(1));
    });
  });
}
