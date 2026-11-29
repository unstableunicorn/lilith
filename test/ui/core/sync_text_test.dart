import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/ui/core/sync_text.dart';

void main() {
  test('in step with the pod, there is nothing to say', () {
    expect(
      syncNoticeFor(unsent: false, blockedBy: null, sending: false),
      isNull,
    );
  });

  test('changes waiting for a network say they are safe on the phone', () {
    final notice = syncNoticeFor(
      unsent: true,
      blockedBy: SyncBlock.network,
      sending: false,
    )!;
    expect(notice.message, contains('Saved on this phone'));
    expect(notice.message, contains('when there is a network'));
    expect(notice.action, SyncAction.tryNow);
  });

  test('no network and nothing to send says the data is the phone’s '
      'copy', () {
    final notice = syncNoticeFor(
      unsent: false,
      blockedBy: SyncBlock.network,
      sending: false,
    )!;
    expect(notice.message, contains('No network'));
    expect(notice.message, contains('copy on this phone'));
    expect(notice.action, SyncAction.tryNow);
  });

  test('a lost session with changes asks for a sign-in to send them', () {
    final notice = syncNoticeFor(
      unsent: true,
      blockedBy: SyncBlock.signIn,
      sending: false,
    )!;
    expect(notice.message, contains('Saved on this phone'));
    expect(notice.message, contains('Sign in again'));
    expect(notice.action, SyncAction.signIn);
  });

  test('a lost session with nothing to send asks for a sign-in too', () {
    final notice = syncNoticeFor(
      unsent: false,
      blockedBy: SyncBlock.signIn,
      sending: false,
    )!;
    expect(notice.message, contains('Sign in again'));
    expect(notice.message, isNot(contains('Saved on this phone')));
    expect(notice.action, SyncAction.signIn);
  });

  test('while sending it says so, with nothing to tap', () {
    final notice = syncNoticeFor(
      unsent: true,
      blockedBy: SyncBlock.network,
      sending: true,
    )!;
    expect(notice.message, contains('Sending'));
    expect(notice.action, isNull);
  });

  test('changes owed with nothing in the way can be sent now', () {
    final notice = syncNoticeFor(
      unsent: true,
      blockedBy: null,
      sending: false,
    )!;
    expect(notice.message, contains('not on your pod yet'));
    expect(notice.action, SyncAction.tryNow);
  });
}
