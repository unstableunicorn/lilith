import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/kept_views.dart';

import '../fakes/fake_device_copy.dart';

void main() {
  const ana = 'https://pod.example/ana/profile/card#me';
  const bo = 'https://pod.example/bo/profile/card#me';
  final morning = DateTime(2026, 6, 3, 9, 30);
  final evening = DateTime(2026, 6, 3, 21, 5);

  late FakeDeviceCopy copy;
  late DeviceKeptViews kept;

  setUp(() {
    copy = FakeDeviceCopy();
    kept = DeviceKeptViews(copy);
  });

  test('nothing kept reads as nothing', () async {
    expect(await kept.read(ana), isNull);
  });

  test('a kept copy is read back with when it was fetched', () async {
    final view = KeptView(content: '{"theirs": 1}', fetchedAt: morning);
    await kept.keep(ana, view);
    final back = await DeviceKeptViews(copy).read(ana);
    expect(back, view);
    expect(back!.fetchedAt, morning);
  });

  test('keeping again replaces the copy', () async {
    await kept.keep(ana, KeptView(content: 'old', fetchedAt: morning));
    await kept.keep(ana, KeptView(content: 'new', fetchedAt: evening));
    expect(await kept.read(ana), KeptView(content: 'new', fetchedAt: evening));
  });

  test('each sharer has their own copy, and forgetting one leaves the '
      'other', () async {
    await kept.keep(ana, KeptView(content: 'ana', fetchedAt: morning));
    await kept.keep(bo, KeptView(content: 'bo', fetchedAt: evening));
    expect((await kept.read(ana))?.content, 'ana');
    expect((await kept.read(bo))?.content, 'bo');
    await kept.forget(ana);
    expect(await kept.read(ana), isNull);
    expect((await kept.read(bo))?.content, 'bo');
  });

  test('copies kept one straight after another all land', () async {
    await Future.wait([
      kept.keep(ana, KeptView(content: 'ana', fetchedAt: morning)),
      kept.keep(bo, KeptView(content: 'bo', fetchedAt: morning)),
    ]);
    expect((await kept.read(ana))?.content, 'ana');
    expect((await kept.read(bo))?.content, 'bo');
  });

  test('a store that cannot be opened reads as nothing, and keeping starts '
      'it afresh', () async {
    await kept.keep(ana, KeptView(content: 'ana', fetchedAt: morning));
    copy.failReads = true;
    expect(await kept.read(ana), isNull);
    await kept.keep(bo, KeptView(content: 'bo', fetchedAt: evening));
    copy.failReads = false;
    expect(await kept.read(ana), isNull);
    expect((await kept.read(bo))?.content, 'bo');
  });

  test('a copy that cannot be kept is let go, and later ones still '
      'land', () async {
    copy.failWrites = true;
    await kept.keep(ana, KeptView(content: 'ana', fetchedAt: morning));
    await kept.forget(ana);
    copy.failWrites = false;
    await kept.keep(bo, KeptView(content: 'bo', fetchedAt: evening));
    expect((await kept.read(bo))?.content, 'bo');
  });

  test('what is in the store is not a document the pod is owed', () async {
    await kept.keep(ana, KeptView(content: 'ana', fetchedAt: morning));
    expect(copy.stored?.unsent, isFalse);
  });
}
