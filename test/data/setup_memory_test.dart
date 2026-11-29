// Set-up on a device that remembers how the pod is protected, so the app
// opens without looking at the pod when there is no network.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/setup_repository.dart';
import 'package:lilith/domain/data_protection.dart';

import '../fakes/fake_pod_setup_service.dart';
import '../fakes/fake_settings_store.dart';

void main() {
  const offline = PodUnavailableException('no network');
  const encryptedHere = PodInspection(
    plainDocumentExists: false,
    keysOnPod: true,
    keyOnDevice: true,
  );
  const encryptedElsewhere = PodInspection(
    plainDocumentExists: false,
    keysOnPod: true,
    keyOnDevice: false,
  );

  late FakePodSetupService pod;
  late FakeSettingsStore settings;
  late SetupRepository repo;

  setUp(() {
    pod = FakePodSetupService();
    settings = FakeSettingsStore();
    repo = SetupRepository(pod, memory: settings);
  });

  group('remembering', () {
    test('a pod found ready is remembered', () async {
      pod.inspection = encryptedHere;
      await repo.inspect();
      expect(settings.protection, DataProtection.encrypted);
    });

    test('choosing plain is remembered', () async {
      await repo.choosePlain();
      expect(settings.protection, DataProtection.plain);
    });

    test('choosing encryption is remembered', () async {
      await repo.chooseEncrypted('a security key');
      expect(settings.protection, DataProtection.encrypted);
    });

    test('unlocking is remembered', () async {
      pod
        ..podKey = 'a security key'
        ..inspection = encryptedElsewhere;
      await repo.inspect();
      expect(settings.protection, isNull);
      await repo.unlock('a security key');
      expect(settings.protection, DataProtection.encrypted);
    });

    test('a set-up that failed is not', () async {
      pod.failSetUp = offline;
      await repo.choosePlain();
      expect(settings.protection, isNull);
    });

    test('signing out forgets it', () async {
      await repo.choosePlain();
      repo.reset();
      await pumpEventQueue();
      expect(settings.protection, isNull);
    });
  });

  group('starting with the protection remembered', () {
    setUp(() => settings.protection = DataProtection.encrypted);

    test('with no network it is ready, and that is no error', () async {
      pod.failInspect = offline;
      await repo.inspect();
      expect(repo.state, const SetupState.ready(DataProtection.encrypted));
      expect(repo.error, isNull);
      expect(settings.protection, DataProtection.encrypted);
    });

    test('with no session at the provider it is ready too', () async {
      pod.failInspect = const PodNotLoggedInException();
      await repo.inspect();
      expect(repo.state, const SetupState.ready(DataProtection.encrypted));
      expect(repo.error, isNull);
    });

    test('it is ready before the pod has answered', () async {
      pod
        ..inspection = encryptedHere
        ..inspectGate = Completer<void>();
      final looking = repo.inspect();
      await pumpEventQueue();
      expect(repo.state, const SetupState.ready(DataProtection.encrypted));
      pod.inspectGate!.complete();
      await looking;
      expect(repo.state, const SetupState.ready(DataProtection.encrypted));
    });

    test('what the pod says wins once it answers', () async {
      pod.inspection = encryptedElsewhere;
      await repo.inspect();
      expect(repo.state, const SetupState.enterKey());
      expect(settings.protection, isNull);
    });

    test('a pod that refuses is still an error', () async {
      pod.failInspect = const PodAccessException('forbidden');
      await repo.inspect();
      expect(repo.error, SetupError.failed);
    });
  });

  group('with nothing remembered', () {
    test('no network is the error it always was', () async {
      pod.failInspect = offline;
      await repo.inspect();
      expect(repo.state, const SetupState.unknown());
      expect(repo.error, SetupError.unreachable);
    });
  });

  group('without a memory', () {
    setUp(() => repo = SetupRepository(pod));

    test('set-up works and remembers nothing', () async {
      settings.protection = DataProtection.plain;
      pod.failInspect = offline;
      await repo.inspect();
      expect(repo.state, const SetupState.unknown());
      expect(repo.error, SetupError.unreachable);
    });
  });
}
