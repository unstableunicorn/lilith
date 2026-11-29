// Keeps trying to bring the pod up to date while the app is open: at an
// interval while something is owed, and at once when the app comes back to
// the front. Nothing runs while the app is closed.

import 'dart:async';

import 'package:lilith/data/health_repository.dart';

class SyncDriver {
  SyncDriver(this._repo, {this.every = const Duration(seconds: 30)}) {
    _repo.addListener(_schedule);
    _schedule();
  }

  final HealthRepository _repo;

  /// How long between tries while something is owed.
  final Duration every;

  Timer? _timer;
  bool _disposed = false;

  // Trying again helps with a pod that could not be reached; a session
  // that is gone needs the person to sign in.
  bool get _owed =>
      _repo.blockedBy != SyncBlock.signIn &&
      (_repo.hasUnsent || _repo.blockedBy == SyncBlock.network);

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
    await _repo.sync();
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
