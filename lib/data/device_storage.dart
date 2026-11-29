// Where the device copy lives on a phone: files in the app's own folder,
// secrets in the platform's key store. Not used on the web.

import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:lilith/data/encrypted_device_copy.dart';
import 'package:path_provider/path_provider.dart';

/// Files in the app's support folder, which no other app can read.
class AppFolderFiles implements DeviceFiles {
  AppFolderFiles({Future<Directory> Function()? folder})
    : _folder = folder ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _folder;

  Future<File> _file(String name) async =>
      File('${(await _folder()).path}/$name');

  @override
  Future<String?> read(String name) async {
    final file = await _file(name);
    if (!file.existsSync()) return null;
    return await file.readAsString();
  }

  /// Writes beside the file and renames over it, so a write cut short
  /// leaves the old copy whole.
  @override
  Future<void> write(String name, String text) async {
    final file = await _file(name);
    await file.parent.create(recursive: true);
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(text, flush: true);
    await fresh.rename(file.path);
  }

  @override
  Future<void> delete(String name) async {
    final file = await _file(name);
    if (file.existsSync()) await file.delete();
  }
}

/// Secrets in the Android Keystore or the iOS Keychain.
class KeyStoreKeys implements DeviceKeys {
  const KeyStoreKeys([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String name) => _storage.read(key: name);

  @override
  Future<void> write(String name, String secret) =>
      _storage.write(key: name, value: secret);

  @override
  Future<void> delete(String name) => _storage.delete(key: name);
}
