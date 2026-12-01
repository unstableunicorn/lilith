// The device copy as one encrypted file per person, its key in the phone's
// key store. AES-256-GCM, each part base64url, the person's WebID as the
// additional authenticated data, so a file opens only for that person.
//
// `v1.<nonce>.<sealed>`: the key is random and lives only in the key store.
// `v2.<salt>.<nonce>.<sealed>`: the key is made from the person's security
// key and the salt, so it can be made again after the key store forgot it.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypter_plus/encrypter_plus.dart';
import 'package:flutter/foundation.dart' show compute, listEquals;
import 'package:lilith/data/device_copy.dart';
import 'package:pointycastle/export.dart' as pc;

/// Named pieces of text in the app's own folder.
abstract interface class DeviceFiles {
  Future<String?> read(String name);
  Future<void> write(String name, String text);
  Future<void> delete(String name);
}

/// Named secrets in the platform's key store.
abstract interface class DeviceKeys {
  Future<String?> read(String name);
  Future<void> write(String name, String secret);
  Future<void> delete(String name);
}

/// How many rounds of PBKDF2 turn a security key into the copy's key: the
/// work someone holding only the file must redo for every guess.
const int securityKeyIterations = 210000;

/// The 256-bit key for a copy from the person's [securityKey] and the
/// copy's own [salt]: PBKDF2 with HMAC-SHA-256. Takes a moment by design,
/// so it runs off the UI's thread.
Future<Uint8List> securityKeyBytes(
  String securityKey,
  Uint8List salt, {
  int iterations = securityKeyIterations,
}) => compute(_pbkdf2, (securityKey, salt, iterations));

Uint8List _pbkdf2((String, Uint8List, int) job) {
  final (securityKey, salt, iterations) = job;
  final derivator = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
    ..init(pc.Pbkdf2Parameters(salt, iterations, 32));
  return derivator.process(Uint8List.fromList(utf8.encode(securityKey)));
}

/// A key in the key store: random, or made from a security key and [salt].
class _Secret {
  const _Secret(this.key, [this.salt]);

  static _Secret? parse(String? stored) {
    if (stored == null) return null;
    try {
      final parts = stored.split('.');
      if (parts.length == 3 && parts[0] == _marker) {
        return _Secret(base64Url.decode(parts[2]), base64Url.decode(parts[1]));
      }
      return _Secret(base64Url.decode(stored));
    } on FormatException {
      return null;
    }
  }

  static const String _marker = 'k2';

  final Uint8List key;
  final Uint8List? salt;

  String get stored => salt == null
      ? base64Url.encode(key)
      : [_marker, base64Url.encode(salt!), base64Url.encode(key)].join('.');
}

class EncryptedDeviceCopy implements DeviceCopy {
  EncryptedDeviceCopy({
    required this.webId,
    required this.files,
    required this.keys,
    this.name = 'copy',
    Random? random,
    this.deriveKey = securityKeyBytes,
  }) : _random = random ?? Random.secure();

  /// Whose copy this is.
  final String webId;

  /// Which of the person's copies this is: its file and key are named
  /// after it.
  final String name;
  final DeviceFiles files;
  final DeviceKeys keys;
  final Random _random;

  /// Makes the copy's key from a security key and a salt; replaced in
  /// tests, where the real one's deliberate slowness would only cost time.
  final Future<Uint8List> Function(String securityKey, Uint8List salt)
  deriveKey;

  static const String _random1 = 'v1';
  static const String _keyed2 = 'v2';
  static const int _keyLength = 32;
  static const int _nonceLength = 12;
  static const int _saltLength = 16;

  bool _survives = false;

  @override
  bool get survivesSignOut => _survives;

  // The names say nothing of who: a hash of the WebID.
  List<int> get _who => sha256.convert(utf8.encode(webId)).bytes;
  String get _id =>
      sha256.convert(utf8.encode(webId)).toString().substring(0, 32);
  String get _fileName => '$name-$_id';
  String get _keyName => 'device_${name}_key_$_id';

  /// The key a stored secret stands for.
  static Uint8List keyBytes(String secret) => _Secret.parse(secret)!.key;

  Uint8List _bytes(int length) => Uint8List.fromList([
    for (var i = 0; i < length; i++) _random.nextInt(256),
  ]);

  Encrypter _cipher(Uint8List key) =>
      Encrypter(AES(Key(key), mode: AESMode.gcm));

  // The salt a file made with a security key carries; null for any other.
  static Uint8List? _saltOf(String? file) {
    if (file == null) return null;
    final parts = file.split('.');
    if (parts.length != 4 || parts[0] != _keyed2) return null;
    try {
      return base64Url.decode(parts[1]);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<DeviceDocument?> read() async {
    final text = await files.read(_fileName);
    if (text == null) return null;
    final secret = _Secret.parse(await keys.read(_keyName));
    if (secret == null) throw const DeviceCopyException('its key is gone');
    try {
      final parts = text.split('.');
      final salt = _saltOf(text);
      final plainKind = parts.length == 3 && parts[0] == _random1;
      if (salt == null && !plainKind) {
        throw const FormatException('not a device copy');
      }
      if (!listEquals(salt, secret.salt)) {
        throw const FormatException('not the key for this copy');
      }
      final plain = _cipher(secret.key).decryptBytes(
        Encrypted(base64Url.decode(parts.last)),
        iv: IV(base64Url.decode(parts[parts.length - 2])),
        associatedData: utf8.encode(webId),
      );
      final json = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      _survives = salt != null;
      return DeviceDocument(
        content: json['content'] as String,
        unsent: json['unsent'] as bool,
        // Absent in a copy written before merging, and while in step.
        base: json['base'] as String?,
      );
    } on Object catch (e) {
      // The type alone: the cause may quote the data.
      throw DeviceCopyException('cannot be opened (${e.runtimeType})');
    }
  }

  @override
  Future<void> write(DeviceDocument document) async {
    try {
      var secret = _Secret.parse(await keys.read(_keyName));
      if (secret == null) {
        secret = _Secret(_bytes(_keyLength));
        await keys.write(_keyName, secret.stored);
      }
      final nonce = _bytes(_nonceLength);
      final sealed = _cipher(secret.key).encryptBytes(
        utf8.encode(
          jsonEncode({
            'unsent': document.unsent,
            'content': document.content,
            'base': ?document.base,
          }),
        ),
        iv: IV(nonce),
        associatedData: utf8.encode(webId),
      );
      final salt = secret.salt;
      await files.write(
        _fileName,
        [
          if (salt == null) _random1 else ...[_keyed2, base64Url.encode(salt)],
          base64Url.encode(nonce),
          base64Url.encode(sealed.bytes),
        ].join('.'),
      );
      _survives = salt != null;
    } on Object catch (e) {
      throw DeviceCopyException('cannot be kept (${e.runtimeType})');
    }
  }

  Future<DeviceDocument?> _readIfPossible() async {
    try {
      return await read();
    } on DeviceCopyException {
      return null;
    }
  }

  Future<void> _keepSecret(String securityKey, Uint8List salt) async {
    final key = await deriveKey(securityKey, salt);
    await keys.write(_keyName, _Secret(key, salt).stored);
  }

  @override
  Future<void> useSecurityKey(String securityKey) async {
    var document = await _readIfPossible();
    final lockedSalt = _saltOf(await files.read(_fileName));
    if (document == null && lockedSalt != null) {
      // Left here at a sign-out: the same security key makes its key again.
      await _keepSecret(securityKey, lockedSalt);
      document = await _readIfPossible();
      if (document != null) return;
    }
    // A salt of its own, and the person's too: no two copies share a key.
    await _keepSecret(
      securityKey,
      Uint8List.fromList([..._bytes(_saltLength), ..._who.take(_saltLength)]),
    );
    if (document == null) {
      // Whatever is there cannot be opened with this key, and never will.
      await files.delete(_fileName);
    } else {
      await write(document);
    }
    _survives = true;
  }

  @override
  Future<void> lock() async {
    final keyed = _saltOf(await files.read(_fileName)) != null;
    await keys.delete(_keyName);
    if (!keyed) await files.delete(_fileName);
  }

  @override
  Future<void> clear() async {
    await files.delete(_fileName);
    await keys.delete(_keyName);
    _survives = false;
  }
}
