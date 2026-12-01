// Keeps trying to bring the app up to date with a pod while the app is
// open: at an interval while something is owed, and at once when the app
// comes back to the front. Nothing runs while the app is closed.

import 'dart:async';

import 'package:flutter/foundation.dart';

/// Something [SyncDriver] keeps trying while the app is open.
abstract interface class Retryable implements Listenable {
  /// True while trying again could help.
  bool get owesRetry;

  Future<void> retry();
}

class SyncDriver {
  SyncDriver(this._repo, {this.every = const Duration(seconds: 30)}) {
    _repo.addListener(_schedule);
    _schedule();
  }

  final Retryable _repo;

  /// How long between tries while something is owed.
  final Duration every;

  Timer? _timer;
  bool _disposed = false;

  bool get _owed => _repo.owesRetry;

  void _schedule() {
    if (_disposed) return;
    if (!_owed) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer(every, _try);
  }

  Future<void> _try() async {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_owed) return;
    await _repo.retry();
    _schedule();
  }

  /// The app came back to the front: try now.
  void resumed() => unawaited(_try());

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _repo.removeListener(_schedule);
  }
}
