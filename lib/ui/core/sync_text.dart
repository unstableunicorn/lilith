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
}) {
  if (sending) {
    return const SyncNoticeText('Sending your changes to your pod…');
  }
  return switch ((blockedBy, unsent)) {
    (SyncBlock.network, true) => const SyncNoticeText(
      'Saved on this phone. Your changes go to your pod when there is a '
      'network.',
      SyncAction.tryNow,
    ),
    (SyncBlock.network, false) => const SyncNoticeText(
      'No network. This is the copy on this phone.',
      SyncAction.tryNow,
    ),
    (SyncBlock.signIn, true) => const SyncNoticeText(
      'Saved on this phone. Sign in again to send your changes to your pod.',
      SyncAction.signIn,
    ),
    (SyncBlock.signIn, false) => const SyncNoticeText(
      'Sign in again to bring this phone up to date with your pod.',
      SyncAction.signIn,
    ),
    (null, true) => const SyncNoticeText(
      'Saved on this phone, not on your pod yet.',
      SyncAction.tryNow,
    ),
    (null, false) => null,
  };
}
