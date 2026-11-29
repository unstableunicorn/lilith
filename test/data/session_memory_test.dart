// The session on a device that remembers who signed in, so the app opens
// without the provider when there is no network.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/domain/pod_provider.dart';

import '../fakes/fake_pod_session_service.dart';
import '../fakes/fake_settings_store.dart';

void main() {
  final saved = PodSession(
    webId: 'https://x/#me',
    provider: PodProvider.unstableUnicorn,
  );

  late FakePodSessionService auth;
  late FakeSettingsStore settings;
  late SessionRepository repo;

  setUp(() {
    auth = FakePodSessionService();
    settings = FakeSettingsStore();
    repo = SessionRepository(auth, settings, remembersLogin: true);
  });

  Future<BuildContext> contextOf(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    return tester.element(find.byType(SizedBox));
  }

  testWidgets('logging in remembers who it was', (tester) async {
    final context = await contextOf(tester);
    await repo.login(PodProvider.unstableUnicorn, context);
    expect(settings.session, repo.session);
    expect(repo.isConnected, isTrue);
  });

  test('a restored session is remembered too', () async {
    auth.restored = saved;
    await repo.restore();
    expect(settings.session, saved);
    expect(repo.isConnected, isTrue);
  });

  group('starting with a remembered login', () {
    setUp(() => settings.session = saved);

    test('and a provider that cannot be reached: still signed in', () async {
      auth.failRestore = const PodUnavailableException('no network');
      await repo.restore();
      expect(repo.session, saved);
      expect(repo.provider, PodProvider.unstableUnicorn);
      expect(repo.isRestoring, isFalse);
      expect(repo.isConnected, isFalse);
    });

    test('and a provider with no session left: still signed in, and not '
        'connected', () async {
      await repo.restore();
      expect(repo.session, saved);
      expect(repo.isConnected, isFalse);
      expect(settings.session, saved);
    });

    test('the session is there before the provider has answered', () async {
      auth
        ..restored = saved
        ..restoreGate = Completer<void>();
      final restoring = repo.restore();
      await pumpEventQueue();
      expect(repo.session, saved);
      expect(repo.isRestoring, isFalse);
      expect(repo.isConnected, isFalse);
      auth.restoreGate!.complete();
      await restoring;
      expect(repo.isConnected, isTrue);
    });

    test('a failure of any kind at the provider is not thrown', () async {
      auth.failRestore = StateError('anything');
      await repo.restore();
      expect(repo.session, saved);
      expect(repo.isConnected, isFalse);
    });

    test('reconnecting later connects once the provider answers', () async {
      auth.failRestore = const PodUnavailableException('no network');
      await repo.restore();
      expect(await repo.reconnect(), isFalse);
      auth
        ..failRestore = null
        ..restored = saved;
      var notified = 0;
      repo.addListener(() => notified++);
      expect(await repo.reconnect(), isTrue);
      expect(repo.isConnected, isTrue);
      expect(notified, greaterThan(0));
    });

    test('reconnecting when connected asks the provider nothing', () async {
      auth.restored = saved;
      await repo.restore();
      final asked = auth.restores;
      expect(await repo.reconnect(), isTrue);
      expect(auth.restores, asked);
    });

    test('the provider naming someone else replaces the remembered '
        'login', () async {
      final someoneElse = PodSession(
        webId: 'https://y/#me',
        provider: PodProvider.unstableUnicorn,
      );
      auth.restored = someoneElse;
      await repo.restore();
      expect(repo.session, someoneElse);
      expect(settings.session, someoneElse);
    });

    testWidgets('signing in again connects', (tester) async {
      final context = await contextOf(tester);
      await repo.restore();
      expect(repo.isConnected, isFalse);
      auth.webId = saved.webId;
      await repo.login(PodProvider.unstableUnicorn, context);
      expect(repo.isConnected, isTrue);
      expect(repo.session, saved);
    });

    test('a provider that cannot be reached does not ask for a '
        'sign-in', () async {
      auth.failRestore = const PodUnavailableException('no network');
      await repo.restore();
      expect(repo.needsSignIn, isFalse);
    });

    test('a provider with no session left asks for a sign-in', () async {
      await repo.restore();
      expect(repo.needsSignIn, isTrue);
      auth.restored = saved;
      await repo.reconnect();
      expect(repo.needsSignIn, isFalse);
    });

    test('signing out works with no network too', () async {
      await repo.restore();
      auth.failLogout = const PodUnavailableException('no network');
      await repo.logout();
      expect(repo.session, isNull);
      expect(settings.session, isNull);
    });

    test('signing out forgets the login', () async {
      await repo.restore();
      await repo.logout();
      expect(repo.session, isNull);
      expect(settings.session, isNull);
      expect(repo.isConnected, isFalse);
    });
  });

  group('where logins are not remembered', () {
    setUp(() => repo = SessionRepository(auth, settings));

    test('a remembered login is not used', () async {
      settings.session = saved;
      await repo.restore();
      expect(repo.session, isNull);
    });

    test('a restored session is not written down', () async {
      auth.restored = saved;
      await repo.restore();
      expect(repo.session, saved);
      expect(repo.isConnected, isTrue);
      expect(settings.session, isNull);
    });

    test('a provider that cannot be reached at start is nobody signed in, '
        'not a crash', () async {
      auth.failRestore = const PodUnavailableException('no network');
      await repo.restore();
      expect(repo.session, isNull);
      expect(repo.isRestoring, isFalse);
      expect(repo.needsSignIn, isFalse);
    });

    test('reconnecting with nobody signed in is false', () async {
      await repo.restore();
      expect(await repo.reconnect(), isFalse);
    });
  });
}
