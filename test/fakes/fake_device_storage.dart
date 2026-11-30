import 'package:lilith/data/encrypted_device_copy.dart';

/// Named pieces of text in memory, standing for the app's own folder.
class FakeDeviceFiles implements DeviceFiles {
  final Map<String, String> held = {};

  @override
  Future<String?> read(String name) async => held[name];

  @override
  Future<void> write(String name, String text) async => held[name] = text;

  @override
  Future<void> delete(String name) async => held.remove(name);
}

/// Secrets in memory, standing for the phone's key store.
class FakeDeviceKeys implements DeviceKeys {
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
