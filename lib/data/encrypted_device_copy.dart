// The device copy as one encrypted file per person, its key in the phone's
// key store.

import 'dart:math';
import 'dart:typed_data';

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

class EncryptedDeviceCopy implements DeviceCopy {
  EncryptedDeviceCopy({
    required this.webId,
    required this.files,
    required this.keys,
    Random? random,
  }) : _random = random ?? Random.secure();

  /// Whose copy this is.
  final String webId;
  final DeviceFiles files;
  final DeviceKeys keys;
  // Kept for the real thing.
  // ignore: unused_field
  final Random _random;

  /// The key a stored secret stands for.
  static Uint8List keyBytes(String secret) => Uint8List(0);

  @override
  Future<DeviceDocument?> read() async => null;

  @override
  Future<void> write(DeviceDocument document) async {}

  @override
  Future<void> clear() async {}
}
