// Set-up hands the security key on the moment the pod has accepted it, so
// the copy on the device can be locked with it.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/setup_repository.dart';
import 'package:lilith/domain/data_protection.dart';

import '../fakes/fake_pod_setup_service.dart';

void main() {
  late FakePodSetupService pod;
  late List<String> given;
  late List<SetupState> stateWhenGiven;
  late SetupRepository repo;

  setUp(() {
    pod = FakePodSetupService();
    given = [];
    stateWhenGiven = [];
    repo = SetupRepository(
      pod,
      onSecurityKey: (key) async {
        given.add(key);
        stateWhenGiven.add(repo.state);
      },
    );
  });

  test(
    'choosing encryption hands the key on, before the app is let in',
    () async {
      await repo.chooseEncrypted('the key');
      expect(given, ['the key']);
      expect(stateWhenGiven.single, isNot(isA<SetupReady>()));
      expect(repo.state, const SetupState.ready(DataProtection.encrypted));
    },
  );

  test('unlocking hands the key on, before the app is let in', () async {
    pod.podKey = 'the key';
    await repo.unlock('the key');
    expect(given, ['the key']);
    expect(stateWhenGiven.single, isNot(isA<SetupReady>()));
    expect(repo.state, const SetupState.ready(DataProtection.encrypted));
  });

  test('a key the pod refuses is not handed on', () async {
    pod.podKey = 'the key';
    await repo.unlock('a guess');
    expect(given, isEmpty);
    expect(repo.error, SetupError.wrongKey);
  });

  test('a set-up that fails hands nothing on', () async {
    pod.failSetUp = const PodUnavailableException('no network');
    await repo.chooseEncrypted('the key');
    expect(given, isEmpty);
  });

  test('a plain pod has no key to hand on', () async {
    await repo.choosePlain();
    expect(given, isEmpty);
  });

  test('changing the key hands the new one on', () async {
    await repo.chooseEncrypted('the key');
    given.clear();
    expect(
      await repo.changeKey('the key', 'a new key'),
      KeyChangeOutcome.changed,
    );
    expect(given, ['a new key']);
  });

  test('a key change that fails hands nothing on', () async {
    await repo.chooseEncrypted('the key');
    given.clear();
    expect(
      await repo.changeKey('not it', 'a new key'),
      KeyChangeOutcome.wrongKey,
    );
    expect(given, isEmpty);
  });

  test('trouble with the device copy does not stop set-up', () async {
    repo = SetupRepository(
      pod,
      onSecurityKey: (_) async => throw StateError('disk full'),
    );
    await repo.chooseEncrypted('the key');
    expect(repo.state, const SetupState.ready(DataProtection.encrypted));
    expect(repo.error, isNull);
    expect(
      await repo.changeKey('the key', 'a new key'),
      KeyChangeOutcome.changed,
    );
  });
}
