import 'package:lilith/data/device_copy.dart';

/// A device copy kept in memory. Set [failReads] to act like a copy that
/// cannot be opened.
class FakeDeviceCopy implements DeviceCopy {
  FakeDeviceCopy([this.stored]);

  DeviceDocument? stored;
  bool failReads = false;
  int writes = 0;
  int clears = 0;

  @override
  Future<DeviceDocument?> read() async {
    if (failReads) throw const DeviceCopyException('cannot open');
    return stored;
  }

  @override
  Future<void> write(DeviceDocument document) async {
    writes++;
    stored = document;
  }

  @override
  Future<void> clear() async {
    clears++;
    stored = null;
  }
}
