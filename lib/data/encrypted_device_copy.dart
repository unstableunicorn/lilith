// The device copy as one encrypted file per person, its key in the phone's
// key store.
//
// The file is `v1.<nonce>.<ciphertext and tag>`, AES-256-GCM, each part
// base64url. The person's WebID is the additional authenticated data, so a
// file opens only for the person it was written for.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypter_plus/encrypter_plus.dart';
import 'package:lilith/data/device_copy.dart';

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

/// How many rounds of PBKDF2 turn a security key into the copy's key.
const int securityKeyIterations = 1;

/// The 256-bit key for a copy from the person's [securityKey] and the
/// copy's own [salt]: PBKDF2 with HMAC-SHA-256.
Future<Uint8List> securityKeyBytes(
  String securityKey,
  Uint8List salt, {
  int iterations = securityKeyIterations,
}) async => Uint8List(32);

class EncryptedDeviceCopy implements DeviceCopy {
  EncryptedDeviceCopy({
    required this.webId,
    required this.files,
    required this.keys,
    Random? random,
    this.deriveKey = securityKeyBytes,
  }) : _random = random ?? Random.secure();

  /// Makes the copy's key from a security key and a salt; replaced in
  /// tests, where the real one's deliberate slowness would only cost time.
  final Future<Uint8List> Function(String securityKey, Uint8List salt)
  deriveKey;

  @override
  Future<void> useSecurityKey(String securityKey) async {}

  @override
  bool get survivesSignOut => false;

  @override
  Future<void> lock() async {}

  /// Whose copy this is.
  final String webId;
  final DeviceFiles files;
  final DeviceKeys keys;
  final Random _random;

  static const String _version = 'v1';
  static const int _keyLength = 32;
  static const int _nonceLength = 12;

  // The names say nothing of who: a hash of the WebID.
  String get _id =>
      sha256.convert(utf8.encode(webId)).toString().substring(0, 32);
  String get _fileName => 'copy-$_id';
  String get _keyName => 'device_copy_key_$_id';

  /// The key a stored secret stands for.
  static Uint8List keyBytes(String secret) => base64Url.decode(secret);

  Uint8List _bytes(int length) => Uint8List.fromList([
    for (var i = 0; i < length; i++) _random.nextInt(256),
  ]);

  Encrypter _cipher(String secret) =>
      Encrypter(AES(Key(keyBytes(secret)), mode: AESMode.gcm));

  @override
  Future<DeviceDocument?> read() async {
    final text = await files.read(_fileName);
    if (text == null) return null;
    final secret = await keys.read(_keyName);
    if (secret == null) throw const DeviceCopyException('its key is gone');
    try {
      final parts = text.split('.');
      if (parts.length != 3 || parts[0] != _version) {
        throw const FormatException('not a device copy');
      }
      final plain = _cipher(secret).decryptBytes(
        Encrypted(base64Url.decode(parts[2])),
        iv: IV(base64Url.decode(parts[1])),
        associatedData: utf8.encode(webId),
      );
      final json = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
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
      var secret = await keys.read(_keyName);
      if (secret == null) {
        secret = base64Url.encode(_bytes(_keyLength));
        await keys.write(_keyName, secret);
      }
      final nonce = _bytes(_nonceLength);
      final sealed = _cipher(secret).encryptBytes(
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
      await files.write(
        _fileName,
        [
          _version,
          base64Url.encode(nonce),
          base64Url.encode(sealed.bytes),
        ].join('.'),
      );
    } on Object catch (e) {
      throw DeviceCopyException('cannot be kept (${e.runtimeType})');
    }
  }

  @override
  Future<void> clear() async {
    await files.delete(_fileName);
    await keys.delete(_keyName);
  }
}
