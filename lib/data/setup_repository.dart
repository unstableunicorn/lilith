// Where set-up stands for the logged-in pod, for the whole app.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/pod_setup_service.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/domain/data_protection.dart';

enum SetupError { unreachable, wrongKey, failed }

/// How a security key change ended. [unchanged]: it failed and the old key
/// still works. [broken]: it failed and the key files could not be put back.
enum KeyChangeOutcome { changed, wrongKey, unchanged, broken }

class SetupRepository extends ChangeNotifier {
  SetupRepository(this._pod, {this.memory, this.onSecurityKey});

  /// Given the security key the moment the pod has accepted it, before the
  /// app is let in, so the copy on the device can be locked with it. Its
  /// failures are its own: set-up goes on.
  final Future<void> Function(String securityKey)? onSecurityKey;

  /// Where the protection is remembered on the device, so the app opens
  /// when the pod cannot be looked at; null where it is not.
  final SettingsStore? memory;

  final PodSetupService _pod;

  SetupState _state = const SetupState.unknown();
  bool _busy = false;
  SetupError? _error;
  String? _errorDetail;

  SetupState get state => _state;
  bool get isBusy => _busy;
  SetupError? get error => _error;

  /// What the pod or the library said about [error], for the user to report.
  String? get errorDetail => _errorDetail;

  /// Finds out what the pod needs. On failure the state stays as it was.
  /// A remembered protection makes it ready at once; the pod is still
  /// looked at, and a pod that cannot be reached then is no error.
  Future<void> inspect() async {
    final remembered = await memory?.readProtection();
    if (remembered != null && _state is SetupUnknown) {
      _state = SetupState.ready(remembered);
      notifyListeners();
    }
    await _run(() async {
      try {
        await _settle(setupStateFor(await _pod.inspect()));
      } on PodUnavailableException {
        if (remembered == null) rethrow;
      } on PodNotLoggedInException {
        if (remembered == null) rethrow;
      }
    });
  }

  Future<void> chooseEncrypted(String securityKey) => _run(() async {
    await _pod.setUpEncryption(securityKey);
    await _handOn(securityKey);
    await _settle(const SetupState.ready(DataProtection.encrypted));
  });

  // The pod has accepted [securityKey]: whoever keeps the device copy
  // learns it now. What goes wrong there is not set-up's failure.
  Future<void> _handOn(String securityKey) async {
    try {
      await onSecurityKey?.call(securityKey);
    } on Object {
      // The copy is then simply not kept under this key.
    }
  }

  Future<void> choosePlain() => _run(() async {
    await _pod.setUpPlain();
    await _settle(const SetupState.ready(DataProtection.plain));
  });

  Future<void> unlock(String securityKey) => _run(() async {
    await _pod.unlock(securityKey);
    await _handOn(securityKey);
    await _settle(const SetupState.ready(DataProtection.encrypted));
  });

  // What the pod says, kept for the next start when it is ready.
  Future<void> _settle(SetupState state) async {
    _state = state;
    if (state case SetupReady(:final protection)) {
      await memory?.writeProtection(protection);
    } else {
      await memory?.clearProtection();
    }
  }

  /// Whether this pod has a security key to change.
  bool get canChangeKey =>
      _state == const SetupState.ready(DataProtection.encrypted);

  /// Changes the security key. Set-up state, busy and error are untouched:
  /// the caller shows its own progress.
  Future<KeyChangeOutcome> changeKey(String currentKey, String newKey) async {
    try {
      await _pod.changeKey(currentKey, newKey);
      await _handOn(newKey);
      return KeyChangeOutcome.changed;
    } on PodWrongKeyException {
      return KeyChangeOutcome.wrongKey;
    } on PodKeyChangeException catch (e) {
      return e.restored ? KeyChangeOutcome.unchanged : KeyChangeOutcome.broken;
    } on PodException {
      return KeyChangeOutcome.unchanged;
    }
  }

  /// Back to unknown, for the next login.
  void reset() {
    _state = const SetupState.unknown();
    _error = null;
    _errorDetail = null;
    notifyListeners();
    unawaited(memory?.clearProtection());
  }

  Future<void> _run(Future<void> Function() action) async {
    _busy = true;
    _error = null;
    _errorDetail = null;
    notifyListeners();
    try {
      await action();
    } on PodWrongKeyException {
      _error = SetupError.wrongKey;
    } on PodUnavailableException catch (e) {
      _error = SetupError.unreachable;
      _errorDetail = e.message;
    } on PodException catch (e) {
      _error = SetupError.failed;
      _errorDetail = e.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
