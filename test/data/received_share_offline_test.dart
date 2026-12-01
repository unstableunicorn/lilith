// A share someone gave this person, shown from the copy kept on the device
// when their pod cannot be reached.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/kept_views.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/share_cipher.dart';
import 'package:lilith/data/pod/share_plan.dart';
import 'package:lilith/data/received_share_repository.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/share.dart';
import 'package:lilith/domain/shared_phases.dart';

import '../fakes/fake_device_copy.dart';
import '../fakes/fake_pod_service.dart';
import '../fakes/fake_share_reader.dart';

void main() {
  const me = 'https://pod.example/me/profile/card#me';
  const ana = 'https://pod.example/ana/profile/card#me';
  final anaRoot = Uri.parse('https://pod.example/ana/');
  final copyUrl = SharePlan.forRecipient(me).documentUrl(anaRoot);
  const codec = HealthDocumentCodec();
  const cipher = ShareCipher();
  const offline = PodUnavailableException('no network');
  final june3 = DateTime(2026, 6, 3, 9, 30);
  final theirs = HealthData.empty.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 5, 28)),
  );
  final newer = theirs.withPeriod(
    PeriodEvent(startDate: DateTime(2026, 4, 30)),
  );
  final share = ReceivedShare(sharerWebId: ana, label: 'Ana', addedOn: june3);

  late HealthRepository health;
  late FakeShareReader reader;
  late DeviceKeptViews kept;
  late DateTime clock;
  late SyncBlock? block;

  ReceivedShareRepository restart() => ReceivedShareRepository(
    health,
    reader,
    ownWebId: me,
    kept: kept,
    connect: () async => block,
    now: () => clock,
  );

  setUp(() async {
    health = HealthRepository(
      FakePodService(),
      protection: DataProtection.plain,
    );
    await health.load();
    reader = FakeShareReader()..roots[ana] = anaRoot;
    reader.documents[copyUrl] = codec.encode(theirs);
    kept = DeviceKeptViews(FakeDeviceCopy());
    clock = june3;
    block = null;
  });

  /// What an earlier run fetched at [june3], then their pod out of reach
  /// and the clock moved on by [later].
  Future<ReceivedShareRepository> offlineAfter(Duration later) async {
    await restart().refresh(share);
    clock = june3.add(later);
    reader.failRead = offline;
    return restart();
  }

  test('a fetched copy is kept with when it was fetched', () async {
    await restart().refresh(share);
    expect(
      await kept.read(ana),
      KeptView(content: codec.encode(theirs), fetchedAt: june3),
    );
  });

  test('a copy fetched just now is not marked as kept', () async {
    final repo = restart();
    await repo.refresh(share);
    expect(repo.viewOf(share).asOf, isNull);
  });

  test('their pod out of reach: the kept copy shows, with when it was '
      'fetched', () async {
    final repo = await offlineAfter(const Duration(hours: 5));
    await repo.refresh(share);
    final view = repo.viewOf(share);
    expect(view, isA<SharedViewReady>());
    expect((view as SharedViewReady).data, theirs);
    expect(view.asOf?.fetchedAt, june3);
    expect(view.asOf?.fetching, isFalse);
  });

  test('the kept copy shows at once while the fetch is under way, and the '
      'fetch replaces it', () async {
    await restart().refresh(share);
    reader
      ..documents[copyUrl] = codec.encode(newer)
      ..readGate = Completer<void>();
    clock = june3.add(const Duration(hours: 1));
    final repo = restart();
    final done = repo.refresh(share);
    await pumpEventQueue();
    final shown = repo.viewOf(share);
    expect(shown, isA<SharedViewReady>());
    expect((shown as SharedViewReady).data, theirs);
    expect(shown.asOf?.fetching, isTrue);

    reader.readGate!.complete();
    await done;
    final fresh = repo.viewOf(share) as SharedViewReady;
    expect(fresh.data, newer);
    expect(fresh.asOf, isNull);
    expect((await kept.read(ana))?.fetchedAt, clock);
  });

  test('a phases copy is kept and shown the same way', () async {
    final phases = SharedPhases(
      updatedOn: june3,
      periods: [PeriodEvent(startDate: DateTime(2026, 5, 28))],
      nextPeriod: DateTime(2026, 6, 25),
    );
    reader.documents[copyUrl] = jsonEncode(phases.toJson());
    final repo = await offlineAfter(const Duration(days: 1));
    await repo.refresh(share);
    final view = repo.viewOf(share);
    expect(view, isA<SharedViewPhases>());
    expect((view as SharedViewPhases).phases, phases);
    expect(view.asOf?.fetchedAt, june3);
  });

  group('a kept copy shows for 7 days after it was fetched', () {
    for (final (name, later, shows) in [
      ('6 days 23 hours on: shows', const Duration(days: 6, hours: 23), true),
      ('7 days on to the minute: shows', const Duration(days: 7), true),
      (
        '7 days and a minute on: hidden',
        const Duration(days: 7, minutes: 1),
        false,
      ),
    ]) {
      test(name, () async {
        final repo = await offlineAfter(later);
        await repo.refresh(share);
        final view = repo.viewOf(share);
        if (shows) {
          expect(view.asOf?.fetchedAt, june3);
        } else {
          expect(view, isA<SharedViewFailed>());
          expect(
            (view as SharedViewFailed).error,
            ReceivedShareError.unreachable,
          );
        }
      });
    }
  });

  test('a copy too old to show is not shown while the fetch is under way '
      'either', () async {
    await restart().refresh(share);
    clock = june3.add(const Duration(days: 8));
    reader.readGate = Completer<void>();
    final repo = restart();
    final done = repo.refresh(share);
    await pumpEventQueue();
    expect(repo.viewOf(share), isA<SharedViewLoading>());
    reader.readGate!.complete();
    await done;
  });

  test('the sharer ending the share deletes the kept copy', () async {
    await restart().refresh(share);
    reader.documents.remove(copyUrl);
    final repo = restart();
    await repo.refresh(share);
    final view = repo.viewOf(share);
    expect(view, isA<SharedViewFailed>());
    expect((view as SharedViewFailed).error, ReceivedShareError.ended);
    expect(await kept.read(ana), isNull);
  });

  test('a wrong code shows the error, not the kept copy', () async {
    final key = ShareKey.generate(Random(5));
    final coded = share.withCode(key.code);
    reader.documents[copyUrl] = cipher.encrypt(
      codec.encode(theirs),
      key,
      Random(1),
    );
    await restart().refresh(coded);
    // Shared again under a new code.
    reader.documents[copyUrl] = cipher.encrypt(
      codec.encode(theirs),
      ShareKey.generate(Random(6)),
      Random(2),
    );
    final repo = restart();
    await repo.refresh(coded);
    final view = repo.viewOf(coded);
    expect(view, isA<SharedViewFailed>());
    expect((view as SharedViewFailed).error, ReceivedShareError.wrongCode);
  });

  test('a copy that cannot be read shows the error, not the kept '
      'copy', () async {
    await restart().refresh(share);
    reader.documents[copyUrl] = '{"version": "not a document"}';
    final repo = restart();
    await repo.refresh(share);
    final view = repo.viewOf(share);
    expect(view, isA<SharedViewFailed>());
    expect((view as SharedViewFailed).error, ReceivedShareError.malformed);
  });

  test('with no network the pod is not asked, and the kept copy '
      'shows', () async {
    await restart().refresh(share);
    block = SyncBlock.network;
    final reads = reader.reads;
    final repo = restart();
    await repo.refresh(share);
    expect(reader.reads, reads);
    expect(repo.viewOf(share).asOf?.fetchedAt, june3);
  });

  // A widget test only for its clock: time passes when the test says so.
  testWidgets('a pod that has not answered in 30 seconds counts as out of '
      'reach', (tester) async {
    await restart().refresh(share);
    reader.readGate = Completer<void>();
    final repo = restart();
    final done = repo.refresh(share);
    await tester.pump(const Duration(seconds: 29));
    expect(repo.viewOf(share).asOf?.fetching, isTrue);
    await tester.pump(const Duration(seconds: 2));
    final view = repo.viewOf(share);
    reader.readGate!.complete();
    await done;
    expect(view.asOf?.fetching, isFalse);
    expect(view.asOf?.fetchedAt, june3);
  });

  test('a session the provider no longer has asks for a sign-in', () async {
    await restart().refresh(share);
    block = SyncBlock.signIn;
    final repo = restart();
    await repo.refresh(share);
    final view = repo.viewOf(share);
    expect(view, isA<SharedViewFailed>());
    expect((view as SharedViewFailed).error, ReceivedShareError.notLoggedIn);
  });

  test('adding a share keeps the copy it read', () async {
    final error = await restart().add(
      sharerWebId: ana,
      label: 'Ana',
      code: null,
      today: june3,
    );
    expect(error, isNull);
    expect((await kept.read(ana))?.fetchedAt, june3);
  });

  test('a new code keeps the copy it opened', () async {
    final key = ShareKey.generate(Random(5));
    reader.documents[copyUrl] = cipher.encrypt(
      codec.encode(newer),
      key,
      Random(1),
    );
    final error = await restart().changeCode(share, key.code);
    expect(error, isNull);
    expect((await kept.read(ana))?.content, codec.encode(newer));
  });

  test('removing a share forgets its kept copy', () async {
    final repo = restart();
    await repo.refresh(share);
    await repo.remove(share);
    expect(await kept.read(ana), isNull);
  });

  group('trying again', () {
    const bo = 'https://pod.example/bo/profile/card#me';
    final boShare = ReceivedShare(sharerWebId: bo, label: 'Bo', addedOn: june3);

    setUp(() async {
      final boRoot = Uri.parse('https://pod.example/bo/');
      reader
        ..roots[bo] = boRoot
        ..documents[SharePlan.forRecipient(me).documentUrl(boRoot)] = codec
            .encode(theirs);
      await health.apply((d) => d.withReceived(share).withReceived(boShare));
    });

    test('nothing is owed while what shows was fetched just now', () async {
      final repo = restart();
      await repo.refreshAll();
      expect(repo.owesRetry, isFalse);
    });

    test('a kept copy shown because their pod was out of reach is owed a '
        'retry', () async {
      final repo = await offlineAfter(const Duration(hours: 1));
      await repo.refresh(share);
      expect(repo.owesRetry, isTrue);
    });

    test('a share out of reach with nothing kept is owed a retry', () async {
      reader.failRead = offline;
      final repo = restart();
      await repo.refresh(share);
      expect(repo.owesRetry, isTrue);
    });

    group('is not owed when trying again cannot help', () {
      for (final (name, cause) in <(String, void Function())>[
        ('the share has ended', () => reader.documents.remove(copyUrl)),
        ('a sign-in is needed', () => block = SyncBlock.signIn),
      ]) {
        test(name, () async {
          cause();
          final repo = restart();
          await repo.refresh(share);
          expect(repo.owesRetry, isFalse);
        });
      }
    });

    test('retrying fetches only the shares owed, and the fetch replaces '
        'the kept copy', () async {
      final repo = restart();
      await repo.refreshAll();
      reader.failRead = offline;
      await repo.refresh(share);
      reader
        ..failRead = null
        ..documents[copyUrl] = codec.encode(newer);
      final reads = reader.reads;
      await repo.retry();
      expect(reader.reads - reads, 1);
      final view = repo.viewOf(share);
      expect(view, isA<SharedViewReady>());
      expect((view as SharedViewReady).data, newer);
      expect(view.asOf, isNull);
      expect(repo.owesRetry, isFalse);
    });

    test('while retrying, what shows stays as it is until the fetch '
        'answers', () async {
      final repo = await offlineAfter(const Duration(hours: 1));
      await repo.refresh(share);
      reader
        ..failRead = null
        ..readGate = Completer<void>();
      final done = repo.retry();
      await pumpEventQueue();
      expect(repo.viewOf(share).asOf?.fetching, isFalse);
      reader.readGate!.complete();
      await done;
      expect(repo.viewOf(share).asOf, isNull);
    });
  });
}
