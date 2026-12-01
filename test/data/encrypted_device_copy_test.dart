import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/encrypted_device_copy.dart';

/// Named blobs in memory, standing for the app's own folder.
class _Files implements DeviceFiles {
  final Map<String, String> held = {};

  @override
  Future<String?> read(String name) async => held[name];

  @override
  Future<void> write(String name, String text) async => held[name] = text;

  @override
  Future<void> delete(String name) async => held.remove(name);
}

/// Secrets in memory, standing for the phone's key store.
class _Keys implements DeviceKeys {
  final Map<String, String> held = {};
  int writes = 0;

  @override
  Future<String?> read(String name) async => held[name];

  @override
  Future<void> write(String name, String secret) async {
    writes++;
    held[name] = secret;
  }

  @override
  Future<void> delete(String name) async => held.remove(name);
}

void main() {
  const me = 'https://pod.example.org/me/profile/card#me';
  const other = 'https://pod.example.org/other/profile/card#me';
  const document = DeviceDocument(
    content: '{"version": 8, "periods": ["a very private thing"]}',
    unsent: true,
  );

  late _Files files;
  late _Keys keys;

  EncryptedDeviceCopy copyFor(String webId) => EncryptedDeviceCopy(
    webId: webId,
    files: files,
    keys: keys,
    random: Random(7),
  );

  setUp(() {
    files = _Files();
    keys = _Keys();
  });

  test('nothing kept reads as no copy', () async {
    expect(await copyFor(me).read(), isNull);
  });

  test('what is written is read back, unsent flag and all', () async {
    await copyFor(me).write(document);
    expect(await copyFor(me).read(), document);
    const sent = DeviceDocument(content: 'x', unsent: false);
    await copyFor(me).write(sent);
    expect(await copyFor(me).read(), sent);
  });

  test('what the pod last had is kept with it, and is as unreadable', () async {
    const owed = DeviceDocument(
      content: 'now',
      unsent: true,
      base: '{"note": "a very secret base"}',
    );
    await copyFor(me).write(owed);
    final back = await copyFor(me).read();
    expect(back, owed);
    expect(back!.base, owed.base);
    expect(files.held.values.single, isNot(contains('secret')));
  });

  test('a copy written before that was kept still opens', () async {
    await copyFor(me).write(document);
    expect((await copyFor(me).read())!.base, isNull);
  });

  test(
    'the file holds nothing readable: not the data, not who it is',
    () async {
      await copyFor(me).write(document);
      expect(files.held, hasLength(1));
      final name = files.held.keys.single;
      final text = files.held.values.single;
      expect(text, isNot(contains('private')));
      expect(text, isNot(contains('periods')));
      expect(text, isNot(contains('unsent')));
      for (final part in ['pod.example.org', 'profile', 'me/']) {
        expect(name, isNot(contains(part)));
        expect(text, isNot(contains(part)));
      }
    },
  );

  test('the key is a full 256 bits, kept in the key store alone', () async {
    await copyFor(me).write(document);
    expect(keys.held, hasLength(1));
    final secret = keys.held.values.single;
    expect(EncryptedDeviceCopy.keyBytes(secret), hasLength(32));
    expect(files.held.values.single, isNot(contains(secret)));
  });

  test('later writes use the same key', () async {
    await copyFor(me).write(document);
    final secret = keys.held.values.single;
    await copyFor(me).write(const DeviceDocument(content: 'y', unsent: false));
    expect(keys.held.values.single, secret);
    expect(keys.writes, 1);
  });

  test('the same document is sealed differently each time', () async {
    final copy = copyFor(me);
    await copy.write(document);
    final first = files.held.values.single;
    await copy.write(document);
    expect(files.held.values.single, isNot(first));
  });

  test('each person has their own copy and their own key', () async {
    await copyFor(me).write(document);
    expect(await copyFor(other).read(), isNull);
    await copyFor(other)
        .write(const DeviceDocument(content: 'theirs', unsent: false));
    expect(files.held, hasLength(2));
    expect(keys.held, hasLength(2));
    expect((await copyFor(me).read())!.content, document.content);
  });

  test(
    'a second copy for the same person keeps its own file and key',
    () async {
      final views = EncryptedDeviceCopy(
        webId: me,
        files: files,
        keys: keys,
        name: 'views',
        random: Random(7),
      );
      await copyFor(me).write(document);
      await views.write(const DeviceDocument(content: 'kept', unsent: false));
      expect(files.held, hasLength(2));
      expect(keys.held, hasLength(2));
      expect(await copyFor(me).read(), document);
      expect((await views.read())!.content, 'kept');
      await views.clear();
      expect(await copyFor(me).read(), document);
    },
  );

  test('the first copy keeps the names it had, so one already on the '
      'phone still opens', () async {
    await copyFor(me).write(document);
    final id = sha256.convert(utf8.encode(me)).toString().substring(0, 32);
    expect(files.held.keys, ['copy-$id']);
    expect(keys.held.keys, ['device_copy_key_$id']);
  });

  test("one person's file under another's name does not open", () async {
    await copyFor(me).write(document);
    await copyFor(other)
        .write(const DeviceDocument(content: 'theirs', unsent: false));
    final mine = files.held.keys.first;
    final theirs = files.held.keys.last;
    // Even with the same key, the file is bound to the person it was for.
    files.held[theirs] = files.held[mine]!;
    keys.held[keys.held.keys.last] = keys.held.values.first;
    expect(copyFor(other).read, throwsA(isA<DeviceCopyException>()));
  });

  test('without its key the copy cannot be opened', () async {
    await copyFor(me).write(document);
    keys.held.clear();
    expect(copyFor(me).read, throwsA(isA<DeviceCopyException>()));
  });

  test('a file that was changed cannot be opened', () async {
    await copyFor(me).write(document);
    final name = files.held.keys.single;
    final text = files.held[name]!;
    final at = text.length - 10;
    final swapped = text[at] == 'A' ? 'B' : 'A';
    files.held[name] = text.replaceRange(at, at + 1, swapped);
    expect(copyFor(me).read, throwsA(isA<DeviceCopyException>()));
  });

  test('a file that is not a copy at all cannot be opened', () async {
    await copyFor(me).write(document);
    files.held[files.held.keys.single] = 'hello';
    expect(copyFor(me).read, throwsA(isA<DeviceCopyException>()));
  });

  test(
    "clearing removes the file and the key, and only this person's",
    () async {
      await copyFor(me).write(document);
      await copyFor(other).write(document);
      await copyFor(me).clear();
      expect(files.held, hasLength(1));
      expect(keys.held, hasLength(1));
      expect(await copyFor(me).read(), isNull);
      expect(await copyFor(other).read(), document);
    },
  );
}
