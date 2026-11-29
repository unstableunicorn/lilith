// Who is logged in, for the whole app. Screens listen to it.

import 'package:flutter/widgets.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/domain/pod_provider.dart';

class SessionRepository extends ChangeNotifier {
  SessionRepository(
    this._auth,
    this._settings, {
    this.onLogout,
    this.remembersLogin = false,
  });

  final PodSessionService _auth;
  final SettingsStore _settings;

  /// Runs when the user signs out, and at no other time.
  final Future<void> Function()? onLogout;

  /// Whether who signed in is kept on the device, so the app opens when the
  /// provider cannot be asked. Only where the data has a device copy too.
  final bool remembersLogin;

  PodSession? _session;
  PodProvider _provider = PodProvider.builtIn.first;
  bool _restoring = false;
  bool _loggingIn = false;
  bool _connected = false;
  // The provider answered, and had no session for this device.
  bool _refused = false;
  Future<bool>? _connecting;

  PodSession? get session => _session;

  /// The provider in use, or the one chosen last time.
  PodProvider get provider => _provider;
  bool get isRestoring => _restoring;
  bool get isLoggingIn => _loggingIn;

  /// Whether the provider has confirmed the session since the app started;
  /// until it has, the pod cannot be read or written.
  bool get isConnected => _connected;

  /// Whether the provider answered that the session is gone, so only a new
  /// sign-in connects again. False while it simply cannot be reached.
  bool get needsSignIn => _session != null && !_connected && _refused;

  /// Brings back a saved session, or at least the last chosen provider.
  /// A remembered login is the session at once; the provider is asked after.
  Future<void> restore() async {
    _restoring = true;
    notifyListeners();
    try {
      final remembered = remembersLogin ? await _settings.readSession() : null;
      if (remembered != null) {
        _session = remembered;
        _provider = remembered.provider;
        _restoring = false;
        notifyListeners();
        await reconnect();
        return;
      }
      PodSession? restored;
      try {
        restored = await _auth.restore();
      } on PodUnavailableException {
        // No network: nobody is signed in until the provider can be asked.
      }
      await _adopt(restored);
      _provider =
          _session?.provider ?? await _settings.readProvider() ?? _provider;
    } finally {
      _restoring = false;
      notifyListeners();
    }
  }

  /// Asks the provider again for a session it could not confirm. True when
  /// connected afterwards. Concurrent calls share one attempt.
  Future<bool> reconnect() {
    if (_connected) return Future.value(true);
    if (_session == null) return Future.value(false);
    return _connecting ??= _reconnect().whenComplete(() => _connecting = null);
  }

  Future<bool> _reconnect() async {
    try {
      final confirmed = await _auth.restore();
      _refused = confirmed == null;
      if (confirmed == null) {
        notifyListeners();
        return false;
      }
      await _adopt(confirmed);
      _provider = confirmed.provider;
      notifyListeners();
      return true;
    } on Object {
      // No network, or the provider is down: the remembered login stands.
      return false;
    }
  }

  // A session the provider vouched for.
  Future<void> _adopt(PodSession? session) async {
    _session = session;
    _connected = session != null;
    if (session != null && remembersLogin) {
      await _settings.writeSession(session);
    }
  }

  /// Warms the login up for [provider]; failures are the login's to report.
  Future<void> prepare(PodProvider provider) async {
    try {
      await _auth.prepare(provider);
    } on Object {
      // The real login reports what is wrong; a failed warm-up is harmless.
    }
  }

  /// Logs in at [provider], remembering the choice first so it survives the
  /// page leaving for the provider on the web. Answers false in that case and
  /// stays logging in: the session arrives through [restore] on the next
  /// start. Rethrows the PodException on failure, with the session as it
  /// was.
  Future<bool> login(PodProvider provider, BuildContext context) async {
    _loggingIn = true;
    notifyListeners();
    try {
      await _settings.writeProvider(provider);
      if (!context.mounted) throw const PodLoginCancelledException();
      final session = await _auth.login(provider, context);
      if (session == null) return false;
      await _adopt(session);
      _provider = provider;
    } on Object {
      _loggingIn = false;
      notifyListeners();
      rethrow;
    }
    _loggingIn = false;
    notifyListeners();
    return true;
  }

  /// Signs out. Where the login is remembered, the device forgets it even
  /// when the provider cannot be told, as with no network.
  Future<void> logout() async {
    try {
      await _auth.logout();
    } on Object {
      if (!remembersLogin) rethrow;
    }
    await onLogout?.call();
    if (remembersLogin) await _settings.clearSession();
    _session = null;
    _connected = false;
    _refused = false;
    notifyListeners();
  }
}
