// The device copy on an encrypted pod: locked with a key made from the
// security key, so signing out can leave it on the phone, unreadable, and
// signing in with the security key opens it again.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/encrypted_device_copy.dart';

import '../fakes/fake_device_storage.dart';

void main() {
  const me = 'https://pod.example.org/me/profile/card#me';
  const other = 'https://pod.example.org/other/profile/card#me';
  const securityKey = 'correct horse battery staple';
  const owed = DeviceDocument(
    content: '{"version": 8, "periods": ["a very private thing"]}',
    unsent: true,
    base: '{"version": 8}',
  );

  late FakeDeviceFiles files;
  late FakeDeviceKeys keys;
  late int derivations;

  // Quick, and still different for every key and salt.
  Future<Uint8List> quick(String key, Uint8List salt) async {
    derivations++;
    return Uint8List.fromList(
      sha256.convert([...salt, ...utf8.encode(key)]).bytes,
    );
  }

  EncryptedDeviceCopy copyFor(String webId) => EncryptedDeviceCopy(
    webId: webId,
    files: files,
    keys: keys,
    random: Random(7),
    deriveKey: quick,
  );

  setUp(() {
    files = FakeDeviceFiles();
    keys = FakeDeviceKeys();
    derivations = 0;
  });

  group('with the security key', () {
    test('what is written is read back', () async {
      final copy = copyFor(me);
      await copy.useSecurityKey(securityKey);
      await copy.write(owed);
      expect(await copyFor(me).read(), owed);
    });

    test('it will outlast a sign-out, and says so', () async {
      final copy = copyFor(me);
      expect(copy.survivesSignOut, isFalse);
      await copy.useSecurityKey(securityKey);
      expect(copy.survivesSignOut, isTrue);
      await copy.write(owed);
      // After a restart, reading it is enough to know.
      final restarted = copyFor(me);
      await restarted.read();
      expect(restarted.survivesSignOut, isTrue);
    });

    test('neither the file nor the key store holds the security key', () async {
      final copy = copyFor(me);
      await copy.useSecurityKey(securityKey);
      await copy.write(owed);
      for (final text in [...files.held.values, ...keys.held.values]) {
        expect(text, isNot(contains(securityKey)));
        expect(text, isNot(contains('private')));
      }
    });

    test('writing does not make the key again each time', () async {
      final copy = copyFor(me);
      await copy.useSecurityKey(securityKey);
      await copy.write(owed);
      await copy.write(owed);
      expect(derivations, 1);
    });
  });

  group('signing out', () {
    late EncryptedDeviceCopy copy;

    setUp(() async {
      copy = copyFor(me);
      await copy.useSecurityKey(securityKey);
      await copy.write(owed);
      await copy.lock();
    });

    test('takes the key off the phone and leaves the file', () {
      expect(keys.held, isEmpty);
      expect(files.held, hasLength(1));
    });

    test('leaves a file nobody can open', () async {
      expect(copyFor(me).read, throwsA(isA<DeviceCopyException>()));
    });

    test('the security key opens it again, changes owed and all', () async {
      final back = copyFor(me);
      await back.useSecurityKey(securityKey);
      expect(await back.read(), owed);
      expect(back.survivesSignOut, isTrue);
    });

    test(
      'a different security key does not, and the file is removed',
      () async {
        final back = copyFor(me);
        await back.useSecurityKey('not the key');
        expect(await back.read(), isNull);
        expect(files.held, isEmpty);
        // What is kept from now on is under the key given.
        await back.write(owed);
        await back.lock();
        final again = copyFor(me);
        await again.useSecurityKey('not the key');
        expect(await again.read(), owed);
      },
    );

    test('someone else signing in sees nothing of it', () async {
      final theirs = copyFor(other);
      await theirs.useSecurityKey(securityKey);
      expect(await theirs.read(), isNull);
      expect(files.held, hasLength(1), reason: 'the first copy is untouched');
    });
  });

  group('without a security key, as on a plain pod', () {
    test('the copy does not outlast a sign-out', () async {
      final copy = copyFor(me);
      await copy.write(owed);
      expect(copy.survivesSignOut, isFalse);
      await copy.lock();
      expect(files.held, isEmpty);
      expect(keys.held, isEmpty);
    });

    test('signing out with nothing kept is fine', () async {
      await copyFor(me).lock();
      expect(files.held, isEmpty);
    });
  });

  group('a copy kept before the security key was known', () {
    test('is moved under the security key, nothing lost', () async {
      await copyFor(me).write(owed);
      final plainFile = files.held.values.single;
      final copy = copyFor(me);
      await copy.useSecurityKey(securityKey);
      expect(files.held.values.single, isNot(plainFile));
      expect(await copy.read(), owed);
      await copy.lock();
      expect(files.held, hasLength(1), reason: 'it now outlasts a sign-out');
      final back = copyFor(me);
      await back.useSecurityKey(securityKey);
      expect(await back.read(), owed);
    });
  });

  group('changing the security key', () {
    test('moves the copy under the new key', () async {
      final copy = copyFor(me);
      await copy.useSecurityKey(securityKey);
      await copy.write(owed);
      await copy.useSecurityKey('a new security key');
      expect(await copy.read(), owed);
      await copy.lock();
      final back = copyFor(me);
      await back.useSecurityKey('a new security key');
      expect(await back.read(), owed);
    });

    test('after which the old key opens nothing', () async {
      final copy = copyFor(me);
      await copy.useSecurityKey(securityKey);
      await copy.write(owed);
      await copy.useSecurityKey('a new security key');
      await copy.lock();
      final back = copyFor(me);
      await back.useSecurityKey(securityKey);
      expect(await back.read(), isNull);
    });
  });

  test('two copies under the same security key use different keys', () async {
    final mine = copyFor(me);
    final theirs = copyFor(other);
    await mine.useSecurityKey(securityKey);
    await theirs.useSecurityKey(securityKey);
    expect(keys.held.values.toSet(), hasLength(2));
  });

  test('clearing removes a copy under the security key too', () async {
    final copy = copyFor(me);
    await copy.useSecurityKey(securityKey);
    await copy.write(owed);
    await copy.clear();
    expect(files.held, isEmpty);
    expect(keys.held, isEmpty);
    expect(copy.survivesSignOut, isFalse);
  });

  group('the real key from a security key', () {
    final salt = Uint8List.fromList(List.generate(16, (i) => i));

    test('is 256 bits, the same for the same key and salt', () async {
      final a = await securityKeyBytes(securityKey, salt, iterations: 1000);
      final b = await securityKeyBytes(securityKey, salt, iterations: 1000);
      expect(a, hasLength(32));
      expect(a, b);
    });

    test('differs with the key, the salt and the work done', () async {
      final a = await securityKeyBytes(securityKey, salt, iterations: 1000);
      expect(
        await securityKeyBytes('another', salt, iterations: 1000),
        isNot(a),
      );
      expect(
        await securityKeyBytes(
          securityKey,
          Uint8List.fromList(List.filled(16, 9)),
          iterations: 1000,
        ),
        isNot(a),
      );
      expect(
        await securityKeyBytes(securityKey, salt, iterations: 1001),
        isNot(a),
      );
    });

    test('is PBKDF2 with HMAC-SHA-256, by a published test vector', () async {
      // RFC 7914, section 11: P = "passwd", S = "salt", c = 1, dkLen = 64;
      // its first 32 bytes are the 32-byte key.
      final key = await securityKeyBytes(
        'passwd',
        Uint8List.fromList(utf8.encode('salt')),
        iterations: 1,
      );
      expect(
        key.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc',
      );
    });

    test('makes guessing slow: at least 200,000 rounds', () {
      expect(securityKeyIterations, greaterThanOrEqualTo(200000));
    });
  });
}
