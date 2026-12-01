import 'dart:async';

import 'package:lilith/data/device_copy.dart';

/// A device copy kept in memory. Set [failReads] to act like a copy that
/// cannot be opened, [failWrites] like one that cannot be kept.
class FakeDeviceCopy implements DeviceCopy {
  FakeDeviceCopy([this.stored]);

  DeviceDocument? stored;
  bool failReads = false;
  bool failWrites = false;
  int writes = 0;
  int clears = 0;
  int locks = 0;

  /// The security keys it was given, in order.
  final List<String> securityKeys = [];

  @override
  bool survivesSignOut = false;

  @override
  Future<DeviceDocument?> read() async {
    if (failReads) throw const DeviceCopyException('cannot open');
    return stored;
  }

  @override
  Future<void> write(DeviceDocument document) async {
    writes++;
    if (failWrites) throw const DeviceCopyException('cannot keep');
    stored = document;
  }

  @override
  Future<void> clear() async {
    clears++;
    stored = null;
    survivesSignOut = false;
  }

  /// When set, taking a security key waits for it, as the real key work
  /// takes a moment.
  Completer<void>? keyGate;

  @override
  Future<void> useSecurityKey(String securityKey) async {
    securityKeys.add(securityKey);
    if (keyGate case final gate?) await gate.future;
    survivesSignOut = true;
  }

  @override
  Future<void> lock() async {
    locks++;
    if (!survivesSignOut) stored = null;
  }
}
