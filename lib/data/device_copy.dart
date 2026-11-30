// A copy of the pod document kept on the device, so the app works when the
// pod cannot be reached.

import 'package:meta/meta.dart';

/// What the device holds: the document, and whether it has changes the pod
/// has not been given yet.
@immutable
class DeviceDocument {
  const DeviceDocument({
    required this.content,
    required this.unsent,
    this.base,
  });

  /// The document as the pod stores it, before any encryption.
  final String content;

  /// True when [content] is newer than the pod's.
  final bool unsent;

  /// The document the pod was last known to hold, kept while changes are
  /// owed so they can be merged with what another device did meanwhile.
  /// Null when [content] is it, or when it was never recorded.
  final String? base;

  @override
  bool operator ==(Object other) =>
      other is DeviceDocument &&
      other.content == content &&
      other.unsent == unsent &&
      other.base == base;

  @override
  int get hashCode => Object.hash(content, unsent, base);
}

/// The copy for one person's document. Implementations keep it encrypted.
abstract interface class DeviceCopy {
  /// The copy, or null when there is none. Throws a [DeviceCopyException]
  /// when there is one that cannot be opened.
  Future<DeviceDocument?> read();

  Future<void> write(DeviceDocument document);

  /// Removes the copy and whatever protects it.
  Future<void> clear();

  /// From now on the copy is locked with a key made from [securityKey], so
  /// it can stay on the device through a sign-out. A copy already there is
  /// moved under that key when it can be opened, and removed when not.
  Future<void> useSecurityKey(String securityKey);

  /// Whether the copy will still be there, unreadable, after [lock]: true
  /// once it is under a security key.
  bool get survivesSignOut;

  /// Signing out: nothing on the device can open the copy afterwards. A
  /// copy under a security key stays, to be opened by [useSecurityKey];
  /// any other is removed.
  Future<void> lock();
}

/// The copy on the device could not be opened or kept.
class DeviceCopyException implements Exception {
  const DeviceCopyException(this.message);
  final String message;

  @override
  String toString() => 'DeviceCopyException: $message';
}
