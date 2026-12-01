// The last copy of each share this person was given, kept on the device so
// it can be shown when the sharer's pod cannot be reached.

import 'dart:async';
import 'dart:convert';

import 'package:lilith/data/device_copy.dart';
import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:meta/meta.dart';

/// One share's copy as it was fetched: the opened document, and when.
@immutable
class KeptView {
  const KeptView({required this.content, required this.fetchedAt});

  /// The document as read from the sharer's pod, after the code opened it.
  final String content;
  final DateTime fetchedAt;

  @override
  bool operator ==(Object other) =>
      other is KeptView &&
      other.content == content &&
      other.fetchedAt.isAtSameMomentAs(fetchedAt);

  @override
  int get hashCode => Object.hash(content, fetchedAt.microsecondsSinceEpoch);
}

/// The copy a person keeps on this device of the shares they were given;
/// null where none is kept. A type of its own, so a provider can tell it
/// from the person's own copy.
@immutable
class SharesCopyFor {
  const SharesCopyFor(this.of);
  final DeviceCopy? Function(PodSession session) of;
}

/// The kept copies, one per sharer's WebID.
abstract interface class KeptViews {
  /// The copy kept for [sharerWebId]; null when there is none, or when
  /// what is kept cannot be opened.
  Future<KeptView?> read(String sharerWebId);

  /// Keeps [view] for [sharerWebId], in place of any before it. Never
  /// throws: a copy that cannot be kept is let go.
  Future<void> keep(String sharerWebId, KeptView view);

  Future<void> forget(String sharerWebId);
}

/// Every sharer's copy in one [DeviceCopy] of the person's.
class DeviceKeptViews implements KeptViews {
  DeviceKeptViews(this._copy);

  final DeviceCopy _copy;

  // The change under way, if any: changes run one at a time, each on what
  // the one before left. Nothing is held between them, so no future
  // outlives the zone it was made in.
  Future<void>? _busy;

  @override
  Future<KeptView?> read(String sharerWebId) async =>
      (await _all())[sharerWebId];

  @override
  Future<void> keep(String sharerWebId, KeptView view) =>
      _change((all) => {...all, sharerWebId: view});

  @override
  Future<void> forget(String sharerWebId) =>
      _change((all) => {...all}..remove(sharerWebId));

  Future<void> _change(
    Map<String, KeptView> Function(Map<String, KeptView> all) change,
  ) async {
    for (var busy = _busy; busy != null; busy = _busy) {
      await busy;
    }
    final done = Completer<void>();
    _busy = done.future;
    try {
      await _write(change(await _all()));
    } on DeviceCopyException {
      // Only a convenience: the next fetch keeps it again.
    } finally {
      _busy = null;
      done.complete();
    }
  }

  // What is kept; nothing when the store cannot be opened or read.
  Future<Map<String, KeptView>> _all() async {
    try {
      final document = await _copy.read();
      if (document == null) return const {};
      final json = jsonDecode(document.content) as Map<String, dynamic>;
      return {
        for (final MapEntry(:key, :value) in json.entries)
          key: KeptView(
            content: (value as Map<String, dynamic>)['content'] as String,
            fetchedAt: DateTime.parse(value['fetchedAt'] as String).toLocal(),
          ),
      };
    } on Object {
      // Cannot be opened, or not the shape written below.
      return const {};
    }
  }

  Future<void> _write(Map<String, KeptView> all) => _copy.write(
    DeviceDocument(
      content: jsonEncode({
        for (final MapEntry(:key, :value) in all.entries)
          key: {
            'content': value.content,
            'fetchedAt': value.fetchedAt.toUtc().toIso8601String(),
          },
      }),
      unsent: false,
    ),
  );
}
