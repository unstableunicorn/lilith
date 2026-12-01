// The one source of truth for the user's health data while the app runs.
//
// Loads the pod document once and, after every change, reads it again and
// merges before writing, so another device's changes are kept. With a
// device copy it also works when the pod cannot be reached: changes are
// kept there first and sent when the pod answers.

import 'package:flutter/foundation.dart';
import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/sync_driver.dart';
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

class HealthRepository extends ChangeNotifier implements Retryable {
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
  // When each piece of the data was last changed, as far as is known.
  EditTimes _edits = {};
  // What the pod was last known to hold: where a merge starts from. Null
  // when that was never recorded.
  HealthData? _base;
  bool _loaded = false;
  bool _isLoading = false;
  Future<void>? _inFlight;
  RepositoryError? _error;
  bool _unsent = false;
  bool _sending = false;
  SyncBlock? _blockedBy;
  Future<void>? _syncing;
  Future<void>? _lastSend;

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

  // Trying again helps with a pod that could not be reached; a session
  // that is gone needs the person to sign in.
  @override
  bool get owesRetry =>
      _blockedBy != SyncBlock.signIn &&
      (_unsent || _blockedBy == SyncBlock.network);

  @override
  Future<void> retry() => sync();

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
    // What this device owes is merged with what the pod has now.
    if (_unsent) {
      await _send(seen: (content: content));
      return;
    }
    _data = onPod;
    _edits = content == null ? {} : _codec.decodeEdits(content);
    _base = onPod;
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
      _edits = _codec.decodeEdits(kept.content);
      _unsent = kept.unsent;
      _base = _baseOf(kept);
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

  // What the pod last had, going by the copy: recorded while changes are
  // owed, the copy itself when none are.
  HealthData? _baseOf(DeviceDocument kept) {
    if (!kept.unsent) return _data;
    final base = kept.base;
    if (base == null) return null;
    try {
      return _codec.decode(base);
    } on MalformedDocumentException {
      return null;
    } on UnsupportedDocumentVersionException {
      return null;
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

  /// Applies [change] to the data and brings the pod up to date. With a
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
    _edits = _codec.stamp(before: _data, after: next, edits: _edits, at: now());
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

  /// Brings the pod up to date, one send at a time. [seen] is the pod's
  /// document when it was read a moment ago, so it is not read twice.
  Future<void> _send({({String? content})? seen}) {
    // Queued only behind a send that is under way, never behind one long
    // done: a finished future from elsewhere is not something to wait on.
    final before = _lastSend;
    late final Future<void> send;
    send =
        (before == null ? _sendOnce(seen) : before.then((_) => _sendOnce(seen)))
            .whenComplete(() {
              if (identical(_lastSend, send)) _lastSend = null;
            });
    return _lastSend = send;
  }

  /// Reads the pod, merges this device's changes with what is there, writes
  /// the result, and records how that went. Never throws.
  Future<void> _sendOnce(({String? content})? seen) async {
    final sent = _data;
    final sentEdits = _edits;
    final keepsCopy = deviceCopy != null;
    if (keepsCopy) {
      _sending = true;
      notifyListeners();
    }
    try {
      await _connect();
      final content = seen == null
          ? await _pod.read(documentPath)
          : seen.content;
      // A pod with no document gets this one whole: there is nothing there
      // to merge with, and nothing was deleted either.
      final merged = content == null
          ? (data: sent, edits: sentEdits)
          : _codec.merge(
              base: _base ?? HealthData.empty,
              device: sent,
              pod: _codec.decode(content),
              deviceEdits: sentEdits,
              podEdits: _codec.decodeEdits(content),
            );
      await _pod.write(
        documentPath,
        _codec.encode(merged.data, edits: merged.edits),
        encrypted: protection == DataProtection.encrypted,
      );
      _blockedBy = null;
      _base = merged.data;
      if (_data == sent) {
        _data = merged.data;
        _edits = merged.edits;
        _unsent = false;
      } else {
        // A change made while this was on its way is still owed; it is
        // carried over onto what the pod now has.
        final carried = _codec.merge(
          base: sent,
          device: _data,
          pod: merged.data,
          deviceEdits: _edits,
          podEdits: merged.edits,
        );
        _data = carried.data;
        _edits = carried.edits;
      }
      await _keep();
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
      // The pod's document is not one this app may write over.
    } on MalformedDocumentException {
      _error = RepositoryError.malformed;
    } on UnsupportedDocumentVersionException {
      _error = RepositoryError.newerVersion;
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

  /// Brings the device copy up to date with the data, [hasUnsent] and,
  /// while changes are owed, what the pod last had.
  Future<void> _keep() async {
    final base = _base;
    try {
      await deviceCopy?.write(
        DeviceDocument(
          content: _codec.encode(_data, edits: _edits),
          unsent: _unsent,
          base: _unsent && base != null ? _codec.encode(base) : null,
        ),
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
