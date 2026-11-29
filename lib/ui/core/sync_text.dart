// What the app says while the phone and the pod are not in step.

import 'package:lilith/data/health_repository.dart';
import 'package:meta/meta.dart';

/// What the person can do about it.
enum SyncAction {
  tryNow('Try now'),
  signIn('Sign in');

  SyncAction(this.label);
  final String label;
}

@immutable
class SyncNoticeText {
  const SyncNoticeText(this.message, [this.action]);
  final String message;

  /// Null while there is nothing to tap.
  final SyncAction? action;
}

/// The line to show, or null when the phone and the pod are in step.
SyncNoticeText? syncNoticeFor({
  required bool unsent,
  required SyncBlock? blockedBy,
  required bool sending,
}) => null;
