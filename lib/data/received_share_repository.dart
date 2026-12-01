// The shares other people gave this user: adding one, fetching its data,
// and forgetting it. The list lives in the user's own pod document.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/kept_views.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/pod/share_cipher.dart';
import 'package:lilith/data/pod/share_plan.dart';
import 'package:lilith/data/pod/share_reader.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/data/sync_driver.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/share.dart';
import 'package:lilith/domain/shared_phases.dart';

/// Why a share could not be read.
enum ReceivedShareError {
  /// Missing or refused: ended, or never made for this user.
  ended,

  /// The copy is encrypted and no code was given.
  needsCode,
  wrongCode,
  malformed,
  unreachable,
  notLoggedIn,
}

/// What this user sees of one sharer's data right now.
sealed class SharedView {
  const SharedView();

  /// Set when what shows is the copy kept on this device, not a fetch
  /// just now.
  AsOf? get asOf => null;
}

/// When a kept copy was fetched, and whether a fetch is under way or found
/// their pod out of reach.
@immutable
class AsOf {
  const AsOf(this.fetchedAt, {required this.fetching});
  final DateTime fetchedAt;

  /// True while a fetch runs; false once it could not reach their pod.
  final bool fetching;
}

class SharedViewLoading extends SharedView {
  const SharedViewLoading();
}

class SharedViewReady extends SharedView {
  const SharedViewReady(this.data, {this.asOf});
  final HealthData data;

  @override
  final AsOf? asOf;
}

/// A "phases only" share: period days and dates, nothing else.
class SharedViewPhases extends SharedView {
  const SharedViewPhases(this.phases, {this.asOf});
  final SharedPhases phases;

  @override
  final AsOf? asOf;
}

class SharedViewFailed extends SharedView {
  const SharedViewFailed(this.error, {this.detail});
  final ReceivedShareError error;
  final String? detail;
}

class ReceivedShareRepository extends ChangeNotifier implements Retryable {
  ReceivedShareRepository(
    this._health,
    this._reader, {
    required this.ownWebId,
    this._settings,
    this.codec = const HealthDocumentCodec(),
    this.cipher = const ShareCipher(),
    this.kept,
    this.connect,
    this.now = DateTime.now,
    this.patience = const Duration(seconds: 30),
  }) {
    _health.addListener(notifyListeners);
  }

  /// How long a sharer's pod has to answer before it counts as out of
  /// reach, as for the person's own pod.
  final Duration patience;

  final HealthRepository _health;
  final ShareReader _reader;
  final SettingsStore? _settings;
  ShareInvite? _invite;

  /// True while a share's pod could not be reached at the last fetch.
  @override
  bool get owesRetry => received.any((s) => _outOfReach(viewOf(s)));

  /// Fetches again the shares whose pod could not be reached, leaving what
  /// shows until a fetch answers.
  @override
  Future<void> retry() async {
    for (final share in received) {
      if (_outOfReach(viewOf(share))) await _refresh(share, quiet: true);
    }
  }

  static bool _outOfReach(SharedView view) => switch (view) {
    SharedViewFailed(error: ReceivedShareError.unreachable) => true,
    _ => view.asOf?.fetching == false,
  };

  /// The last copy of each share, kept on this device; null where none is
  /// kept, as on the web.
  final KeptViews? kept;

  /// Asks the provider for the session before a pod is read, as the
  /// person's own data does: null when it can be, else what is in the way.
  final Future<SyncBlock?> Function()? connect;

  /// The clock, for when a copy was fetched and how old it is.
  final DateTime Function() now;

  /// How long a kept copy may still show once their pod cannot be reached.
  static const Duration keptFor = Duration(days: 7);

  /// This user's WebID, which names the folder on every sharer's pod.
  final String ownWebId;
  final HealthDocumentCodec codec;
  final ShareCipher cipher;

  final Map<String, SharedView> _views = {};

  List<ReceivedShare> get received => _health.data.received;

  /// An invite the app was opened with and the user has not acted on.
  ShareInvite? get pendingInvite => _invite;

  /// Picks up the invite kept across the login, if any.
  Future<void> loadInvite() async {
    _invite = await _settings?.readInvite();
    notifyListeners();
  }

  /// [loadInvite] with nothing to wait for, for a provider's create.
  void loadInviteLater() => unawaited(loadInvite());

  Future<void> clearInvite() async {
    _invite = null;
    await _settings?.clearInvite();
    notifyListeners();
  }

  /// The latest fetch for [share]; loading until [refresh] has run.
  SharedView viewOf(ReceivedShare share) =>
      _views[share.sharerWebId] ?? const SharedViewLoading();

  /// Fetches the share once to prove it can be read, then records it.
  /// Null on success, else why not; nothing is recorded on failure.
  Future<ReceivedShareError?> add({
    required String sharerWebId,
    required String label,
    required String? code,
    required DateTime today,
  }) async {
    final share = ReceivedShare(
      sharerWebId: sharerWebId.trim(),
      label: label.trim(),
      addedOn: today,
      code: (code ?? '').trim().isEmpty ? null : code!.trim(),
    );
    final view = await _fetch(share);
    if (view is SharedViewFailed) return view.error;
    _views[share.sharerWebId] = view;
    await _health.apply((d) => d.withReceived(share));
    if (_invite?.sharerWebId == share.sharerWebId) await clearInvite();
    return null;
  }

  /// Takes a new code for [share], as after a re-share: proves it opens the
  /// copy, then records it. Null on success, else why not; nothing changes
  /// on failure.
  Future<ReceivedShareError?> changeCode(
    ReceivedShare share,
    String? code,
  ) async {
    final updated = share.withCode(
      (code ?? '').trim().isEmpty ? null : code!.trim(),
    );
    final view = await _fetch(updated);
    if (view is SharedViewFailed) return view.error;
    _views[share.sharerWebId] = view;
    await _health.apply((d) => d.withReceived(updated));
    return null;
  }

  /// Fetches [share] again. Its kept copy shows meanwhile, and stays when
  /// their pod cannot be reached.
  Future<void> refresh(ReceivedShare share) => _refresh(share);

  /// [refresh]; when [quiet], what shows stays until the fetch answers.
  Future<void> _refresh(ReceivedShare share, {bool quiet = false}) async {
    final id = share.sharerWebId;
    final old = await _keptCopy(id);
    if (!quiet) {
      _views[id] = _keptView(old, fetching: true) ?? const SharedViewLoading();
      notifyListeners();
    }
    final view = await _fetch(share);
    _views[id] = switch (view) {
      SharedViewFailed(error: ReceivedShareError.unreachable) =>
        _keptView(old, fetching: false) ?? view,
      _ => view,
    };
    notifyListeners();
  }

  /// The copy kept for [sharerWebId] while it is young enough to show.
  Future<KeptView?> _keptCopy(String sharerWebId) async {
    final copy = await kept?.read(sharerWebId);
    if (copy == null || now().difference(copy.fetchedAt) > keptFor) {
      return null;
    }
    return copy;
  }

  /// [copy] marked with when it was fetched; null without one, or when it
  /// cannot be read.
  SharedView? _keptView(KeptView? copy, {required bool fetching}) {
    if (copy == null) return null;
    try {
      return _viewOf(copy.content, AsOf(copy.fetchedAt, fetching: fetching));
    } on Object {
      return null;
    }
  }

  /// Fetches every share again, one after another.
  Future<void> refreshAll() async {
    for (final share in received) {
      await refresh(share);
    }
  }

  /// Fetches the shares not looked at yet, so a list can show their state.
  Future<void> refreshUnseen() async {
    for (final share in received) {
      if (!_views.containsKey(share.sharerWebId)) await refresh(share);
    }
  }

  Future<void> remove(ReceivedShare share) async {
    _views.remove(share.sharerWebId);
    await kept?.forget(share.sharerWebId);
    await _health.apply((d) => d.withoutReceived(share.sharerWebId));
  }

  /// The copy on the sharer's pod, as stored there.
  Future<String> _read(ReceivedShare share) async {
    final root = await _reader.podRootOf(share.sharerWebId);
    return await _reader.readDocument(
      SharePlan.forRecipient(ownWebId).documentUrl(root),
    );
  }

  /// Reads [share] from their pod and keeps what opened; when the share
  /// has ended, its kept copy goes.
  Future<SharedView> _fetch(ReceivedShare share) async {
    try {
      switch (await connect?.call()) {
        case SyncBlock.signIn:
          throw const PodNotLoggedInException();
        case SyncBlock.network:
          throw const PodUnavailableException('the provider cannot be reached');
        case null:
          break;
      }
      final json = _open(await _read(share).timeout(patience), share.code);
      final view = _viewOf(json);
      await kept?.keep(
        share.sharerWebId,
        KeptView(content: json, fetchedAt: now()),
      );
      return view;
    } on PodNotLoggedInException {
      return const SharedViewFailed(ReceivedShareError.notLoggedIn);
    } on PodAccessException {
      await kept?.forget(share.sharerWebId);
      return const SharedViewFailed(ReceivedShareError.ended);
    } on PodUnavailableException catch (e) {
      return SharedViewFailed(
        ReceivedShareError.unreachable,
        detail: e.message,
      );
    } on PodException catch (e) {
      return SharedViewFailed(
        ReceivedShareError.unreachable,
        detail: e.message,
      );
    } on TimeoutException {
      return const SharedViewFailed(
        ReceivedShareError.unreachable,
        detail: 'no answer in time',
      );
    } on _NeedsCode {
      return const SharedViewFailed(ReceivedShareError.needsCode);
    } on ShareUndecryptableException {
      return const SharedViewFailed(ReceivedShareError.wrongCode);
    } on MalformedDocumentException catch (e) {
      return SharedViewFailed(ReceivedShareError.malformed, detail: '$e');
    } on UnsupportedDocumentVersionException catch (e) {
      return SharedViewFailed(ReceivedShareError.malformed, detail: '$e');
    }
  }

  SharedView _viewOf(String json, [AsOf? asOf]) => switch (_phasesIn(json)) {
    final phases? => SharedViewPhases(phases, asOf: asOf),
    null => SharedViewReady(codec.decode(json), asOf: asOf),
  };

  /// The phases in [json] when it is a phases copy; null for anything else,
  /// which the health document codec then reads.
  static SharedPhases? _phasesIn(String json) {
    final Object? doc;
    try {
      doc = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (doc is! Map<String, dynamic> || !isPhasesJson(doc)) return null;
    try {
      return SharedPhases.fromJson(doc);
    } on Object catch (e) {
      throw MalformedDocumentException(e);
    }
  }

  /// Plain JSON as it is; a JWE through the code.
  String _open(String content, String? code) {
    if (!isEnvelope(content)) return content;
    final key = code == null ? null : ShareKey.fromCode(code);
    if (key == null) throw const _NeedsCode();
    return cipher.decrypt(content, key);
  }

  /// A compact JWE has five dot-separated parts and no braces.
  static bool isEnvelope(String content) {
    final text = content.trim();
    return !text.startsWith('{') && text.split('.').length == 5;
  }

  @override
  void dispose() {
    _health.removeListener(notifyListeners);
    super.dispose();
  }
}

class _NeedsCode implements Exception {
  const _NeedsCode();
}
