// Merging what two devices did to the pod document, piece by piece.
//
// A piece is what changes on its own: one day's log, one period, one
// reading, one shopping item, one share, the health profile as a whole.
// Each has a key. Given the document both devices started from, a piece
// changed on one side only is taken from that side; changed on both, the
// newer change wins, and an edit beats a deletion.

import 'dart:convert';

/// The lists of the document, and the fields that tell one item from
/// another within each.
const Map<String, List<String>> _lists = {
  'readings': ['date'],
  'periods': ['startDate'],
  'dailyLogs': ['date'],
  'remedyFeedback': ['symptom', 'remedy'],
  'shopping': ['name'],
  'shares': ['recipient'],
  'received': ['sharer'],
  'wearableNights': ['date'],
};

/// The parts of the document that are each one piece. A part named with
/// others travels with them.
const Map<String, List<String>> _wholes = {
  'profile': ['profile'],
  'mode': ['mode'],
  'following': ['following'],
  'logGroups': ['logGroups', 'logGroupsOffered'],
  'guideDismissed': ['guideDismissed'],
  'bleedingCheckHidden': ['bleedingCheckHidden'],
};

/// The pieces of [doc] by key, in the document's order.
Map<String, Object> piecesOf(Map<String, dynamic> doc) => {
  for (final MapEntry(key: list, value: fields) in _lists.entries)
    for (final item in (doc[list] as List? ?? const []))
      '$list/${[for (final f in fields) (item as Map)[f]].join('|')}':
          item as Object,
  for (final MapEntry(key: name, value: parts) in _wholes.entries)
    if (doc[parts.first] != null)
      name: {
        for (final part in parts)
          if (doc[part] != null) part: doc[part],
      },
};

/// The document made of [pieces], lists in the pieces' order.
Map<String, dynamic> documentOf(Map<String, Object> pieces) => {
  for (final list in _lists.keys)
    list: [
      for (final MapEntry(:key, :value) in pieces.entries)
        if (key.startsWith('$list/')) value,
    ],
  for (final name in _wholes.keys)
    if (pieces[name] case final Map<dynamic, dynamic> whole)
      for (final MapEntry(:key, :value) in whole.entries) key as String: value,
};

// Two pieces are the same when they are written the same.
String? _written(Object? piece) => piece == null ? null : jsonEncode(piece);

/// [edits] with [at] for every piece that differs between [before] and
/// [after], and nothing for a piece that is gone.
Map<String, DateTime> stampPieces({
  required Map<String, Object> before,
  required Map<String, Object> after,
  required Map<String, DateTime> edits,
  required DateTime at,
}) => {
  for (final MapEntry(:key, :value) in after.entries)
    if (_written(value) != _written(before[key])) key: at else key: ?edits[key],
};

/// What [device] and [pod] made of [base], brought together: the pieces,
/// and for each the time of the change that won, where one is known.
({Map<String, Object> pieces, Map<String, DateTime> edits}) mergePieces({
  required Map<String, Object> base,
  required Map<String, Object> device,
  required Map<String, Object> pod,
  required Map<String, DateTime> deviceEdits,
  required Map<String, DateTime> podEdits,
}) {
  final pieces = <String, Object>{};
  final edits = <String, DateTime>{};
  // The device's order first, then what only the pod has.
  for (final key in {...device.keys, ...pod.keys}) {
    final was = _written(base[key]);
    final here = _written(device[key]);
    final there = _written(pod[key]);
    final fromPod = _podWins(
      was: was,
      here: here,
      there: there,
      changedHere: deviceEdits[key],
      changedThere: podEdits[key],
    );
    final winner = fromPod ? pod[key] : device[key];
    if (winner == null) continue;
    pieces[key] = winner;
    final time = here == there
        ? _later(deviceEdits[key], podEdits[key])
        : (fromPod ? podEdits : deviceEdits)[key];
    if (time != null) edits[key] = time;
  }
  return (pieces: pieces, edits: edits);
}

bool _podWins({
  required String? was,
  required String? here,
  required String? there,
  required DateTime? changedHere,
  required DateTime? changedThere,
}) {
  if (here == there) return false;
  // Changed on one side only: that side's change, a deletion included.
  if (here == was) return true;
  if (there == was) return false;
  // Changed on both. An edit beats a deletion, whichever came later.
  if (here == null) return true;
  if (there == null) return false;
  // Two edits: the newer one. With no time for the pod's, the device that
  // holds the change keeps it.
  if (changedThere == null) return false;
  return changedHere == null || changedThere.isAfter(changedHere);
}

DateTime? _later(DateTime? a, DateTime? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a.isAfter(b) ? a : b;
}
