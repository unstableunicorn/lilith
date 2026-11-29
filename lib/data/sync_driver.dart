// Keeps trying to bring the pod up to date while the app is open.

import 'package:lilith/data/health_repository.dart';

class SyncDriver {
  SyncDriver(this._repo, {this.every = const Duration(seconds: 30)});

  // Kept for the real thing.
  // ignore: unused_field
  final HealthRepository _repo;

  /// How long between tries while something is owed.
  final Duration every;

  /// The app came back to the front: try now.
  void resumed() {}

  void dispose() {}
}
