// The one source of truth for the user's health data while the app runs.
//
// Holds a HealthData value, loads it from the pod document once, and writes
// the whole document back after every change. Screens listen for changes.
//
// With a device copy the app also works when the pod cannot be reached: it
// starts from the copy, keeps every change there first, and sends what the
// pod has not been given when it answers again.

import 'package:flutter/foundation.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';

/// What last went wrong, for the UI to phrase.
enum RepositoryError {
  notLoggedIn,
  loadFailed,
  malformed,
  newerVersion,
  saveFailed,

  /// A change was attempted before a load succeeded.
  notLoaded,
}

/// What keeps the device's changes from reaching the pod.
enum SyncBlock {
  /// The pod cannot be reached.
  network,

  /// The session is gone; the user has to sign in again.
  signIn,
}

class HealthRepository extends ChangeNotifier {
  HealthRepository(
    this._pod, {
    required this.protection,
    this.deviceCopy,
    this.connect,
    this.now = DateTime.now,
    HealthDocumentCodec? codec,
  }) : _codec = codec ?? const HealthDocumentCodec();

  /// The clock a change is timed by, injected so tests pick the time.
  final DateTime Function() now;

  /// Makes sure the provider has confirmed the session before the pod is
  /// tried; answers what stands in the way, or null when nothing does.
  final Future<SyncBlock?> Function()? connect;

  /// How the document is stored; it decides the document's path and whether
  /// writes are encrypted.
  final DataProtection protection;

  /// The copy kept on the device; null where there is none, as on the web.
  final DeviceCopy? deviceCopy;

  final PodService _pod;
  final HealthDocumentCodec _codec;

  String get documentPath => protection.documentPath;

  HealthData _data = HealthData.empty;
  bool _loaded = false;
  bool _isLoading = false;
  Future<void>? _inFlight;
  RepositoryError? _error;
  bool _unsent = false;
  bool _sending = false;
  SyncBlock? _blockedBy;
  Future<void>? _syncing;

  HealthData get data => _data;
  bool get isLoaded => _loaded;
  bool get isLoading => _isLoading;
  RepositoryError? get error => _error;

  /// Whether the device holds changes the pod has not been given.
  bool get hasUnsent => _unsent;

  /// Why the pod is not up to date with the device, if it is not.
  SyncBlock? get blockedBy => _blockedBy;

  /// Whether unsent changes are on their way to the pod right now.
  bool get isSending => _sending;

  /// Reads the document. A missing document is an empty one. Does nothing
  /// once loaded unless [force]; concurrent calls share one read.
  Future<void> load({bool force = false}) {
    if (_inFlight case final inFlight?) return inFlight;
    if (_loaded && !force) return Future.value();
    _isLoading = true;
    _error = null;
    notifyListeners();
    return _inFlight = _load().whenComplete(() {
      _isLoading = false;
      _inFlight = null;
      notifyListeners();
    });
  }

  Future<void> _load() async {
    if (!_loaded) await _startFromCopy();
    final String? content;
    try {
      await _connect();
      content = await _pod.read(documentPath);
    } on PodNotLoggedInException {
      _stopped(SyncBlock.signIn, otherwise: RepositoryError.notLoggedIn);
      return;
    } on PodUnavailableException {
      _stopped(SyncBlock.network, otherwise: RepositoryError.loadFailed);
      return;
    } on PodException {
      _error = RepositoryError.loadFailed;
      return;
    }
    final HealthData onPod;
    try {
      onPod = content == null ? HealthData.empty : _codec.decode(content);
    } on MalformedDocumentException {
      _error = RepositoryError.malformed;
      return;
    } on UnsupportedDocumentVersionException {
      _error = RepositoryError.newerVersion;
      return;
    }
    _blockedBy = null;
    // The device's changes win over the pod's document as a whole.
    if (_unsent) {
      await _send();
      return;
    }
    _data = onPod;
    _loaded = true;
    await _keep();
  }

  /// Shows the copy on the device, when there is a readable one.
  Future<void> _startFromCopy() async {
    final copy = deviceCopy;
    if (copy == null) return;
    try {
      final kept = await copy.read();
      if (kept == null) return;
      _data = _codec.decode(kept.content);
      _unsent = kept.unsent;
      _loaded = true;
      notifyListeners();
    } on DeviceCopyException {
      // Unreadable: the pod's document is the only one there is.
    } on MalformedDocumentException {
      // Not a document: the same.
    } on UnsupportedDocumentVersionException {
      // Written by a newer app: the same.
    }
  }

  // The pod did not answer. Working from the copy that is no error, only a
  // reason the two are not in step; without one it is [otherwise].
  void _stopped(SyncBlock block, {required RepositoryError otherwise}) {
    if (deviceCopy != null && _loaded) {
      _blockedBy = block;
    } else {
      _error = otherwise;
    }
  }

  /// Applies [change] to the data and writes the document back. With a
  /// device copy the change is kept there first, and a pod that cannot be
  /// reached is no error. Otherwise, on a failed write the change is kept in
  /// memory and [error] says so.
  Future<void> apply(HealthData Function(HealthData data) change) async {
    if (!_loaded) {
      _error = RepositoryError.notLoaded;
      notifyListeners();
      return;
    }
    final next = change(_data);
    if (next == _data) return;
    _data = next;
    _error = null;
    if (deviceCopy != null) _unsent = true;
    notifyListeners();
    await _keep();
    await _send();
  }

  /// Sends what is unsent, or reads the pod again after a start without it.
  /// Concurrent calls share one attempt.
  Future<void> sync() {
    if (_syncing case final syncing?) return syncing;
    if (deviceCopy == null || !_loaded) return Future.value();
    final Future<void> work;
    if (_unsent) {
      work = _send();
    } else if (_blockedBy != null) {
      work = load(force: true);
    } else {
      return Future.value();
    }
    return _syncing = work.whenComplete(() => _syncing = null);
  }

  /// Writes the data to the pod and records how that went.
  Future<void> _send() async {
    final sent = _data;
    final keepsCopy = deviceCopy != null;
    if (keepsCopy) {
      _sending = true;
      notifyListeners();
    }
    try {
      await _connect();
      await _pod.write(
        documentPath,
        _codec.encode(sent),
        encrypted: protection == DataProtection.encrypted,
      );
      _blockedBy = null;
      // A change made while this was on its way is still owed.
      if (keepsCopy && _data == sent) {
        _unsent = false;
        await _keep();
      }
    } on PodNotLoggedInException {
      if (keepsCopy) {
        _blockedBy = SyncBlock.signIn;
      } else {
        _error = RepositoryError.notLoggedIn;
      }
    } on PodUnavailableException {
      if (keepsCopy) {
        _blockedBy = SyncBlock.network;
      } else {
        _error = RepositoryError.saveFailed;
      }
    } on PodException {
      _error = RepositoryError.saveFailed;
    }
    _sending = false;
    notifyListeners();
  }

  /// Has the session confirmed before the pod is tried. What stands in the
  /// way is thrown as the failure the pod itself would give.
  Future<void> _connect() async {
    switch (await connect?.call()) {
      case SyncBlock.signIn:
        throw const PodNotLoggedInException();
      case SyncBlock.network:
        throw const PodUnavailableException('the provider cannot be reached');
      case null:
        return;
    }
  }

  /// Brings the device copy up to date with the data and [hasUnsent].
  Future<void> _keep() async {
    try {
      await deviceCopy?.write(
        DeviceDocument(content: _codec.encode(_data), unsent: _unsent),
      );
    } on DeviceCopyException {
      // The data is still in memory and goes to the pod as usual.
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
