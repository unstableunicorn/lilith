// Bringing together what two devices did to the same document since they
// last agreed on it.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/domain/app_mode.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/health_profile.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/share.dart';
import 'package:lilith/domain/shopping_item.dart';
import 'package:lilith/domain/temperature_reading.dart';

void main() {
  const codec = HealthDocumentCodec();
  final earlier = DateTime.utc(2026, 11, 29, 8);
  final later = DateTime.utc(2026, 11, 29, 20);
  final day1 = DateTime(2026, 11, 1);
  final day2 = DateTime(2026, 11, 2);
  final day3 = DateTime(2026, 11, 3);

  DailyLog log(DateTime day, {String? note, int? pain}) => DailyLog(
    date: day,
    flow: FlowIntensity.light,
    note: note,
    painLevel: pain,
  );

  final base = HealthData.empty
      .withDailyLog(log(day1, note: 'as it was'))
      .withPeriod(PeriodEvent(startDate: day1));

  /// What a device ends up with: its data, and when each piece changed.
  ({HealthData data, EditTimes edits}) did(
    HealthData Function(HealthData) change, {
    required DateTime at,
    HealthData? from,
  }) {
    final before = from ?? base;
    final after = change(before);
    return (
      data: after,
      edits: codec.stamp(before: before, after: after, edits: {}, at: at),
    );
  }

  HealthData merge(
    ({HealthData data, EditTimes edits}) device,
    ({HealthData data, EditTimes edits}) pod, {
    HealthData? from,
  }) => codec
      .merge(
        base: from ?? base,
        device: device.data,
        pod: pod.data,
        deviceEdits: device.edits,
        podEdits: pod.edits,
      )
      .data;

  final untouched = (data: base, edits: <String, DateTime>{});

  group('different things changed on each device', () {
    test('a day logged on each is kept from both', () {
      final merged = merge(
        did((d) => d.withDailyLog(log(day2)), at: earlier),
        did((d) => d.withDailyLog(log(day3)), at: later),
      );
      expect(merged.dailyLogs.map((l) => l.date), [day1, day2, day3]);
    });

    test('a period on one and a reading on the other are both kept', () {
      final merged = merge(
        did((d) => d.withPeriod(PeriodEvent(startDate: day3)), at: earlier),
        did(
          (d) => d.withReading(TemperatureReading(date: day2, celsius: 36.5)),
          at: later,
        ),
      );
      expect(merged.periods.map((p) => p.startDate), [day1, day3]);
      expect(merged.readings.single.celsius, 36.5);
    });

    test('only the pod changed: the pod is the result', () {
      final pod = did((d) => d.withDailyLog(log(day2)), at: later);
      expect(merge(untouched, pod), pod.data);
    });

    test('only the device changed: the device is the result', () {
      final device = did((d) => d.withDailyLog(log(day2)), at: later);
      expect(merge(device, untouched), device.data);
    });

    test('nothing changed: nothing changes', () {
      expect(merge(untouched, untouched), base);
    });
  });

  group('the same day edited on both', () {
    HealthData here(HealthData d) => d.withDailyLog(log(day1, note: 'here'));
    HealthData there(HealthData d) => d.withDailyLog(log(day1, note: 'there'));

    test('the newer edit wins when it is the pod’s', () {
      final merged = merge(did(here, at: earlier), did(there, at: later));
      expect(merged.dailyLogs.single.note, 'there');
    });

    test('the newer edit wins when it is the device’s', () {
      final merged = merge(did(here, at: later), did(there, at: earlier));
      expect(merged.dailyLogs.single.note, 'here');
    });

    test('the same edit on both is no conflict', () {
      final merged = merge(did(here, at: earlier), did(here, at: later));
      expect(merged.dailyLogs.single.note, 'here');
    });

    test('with no times known, the device holding the change keeps it', () {
      final merged = merge(
        (data: here(base), edits: {}),
        (data: there(base), edits: {}),
      );
      expect(merged.dailyLogs.single.note, 'here');
    });

    test('a time known only for the pod is newer than none', () {
      final merged = merge((
        data: here(base),
        edits: {},
      ), did(there, at: earlier));
      expect(merged.dailyLogs.single.note, 'there');
    });

    test('the rest of the data is merged all the same', () {
      final merged = merge(
        did((d) => here(d).withDailyLog(log(day2)), at: earlier),
        did((d) => there(d).withDailyLog(log(day3)), at: later),
      );
      expect(merged.dailyLogs.map((l) => l.date), [day1, day2, day3]);
      expect(merged.dailyLogs.first.note, 'there');
    });
  });

  group('deleted on one device', () {
    HealthData remove(HealthData d) => d.withoutDailyLog(day1);
    HealthData edit(HealthData d) => d.withDailyLog(log(day1, note: 'kept'));

    test('and untouched on the other: it is gone', () {
      expect(merge(did(remove, at: later), untouched).dailyLogs, isEmpty);
      expect(merge(untouched, did(remove, at: later)).dailyLogs, isEmpty);
    });

    test('and edited on the other: the edit is kept, even when the delete '
        'came later', () {
      expect(
        merge(
          did(remove, at: later),
          did(edit, at: earlier),
        ).dailyLogs.single.note,
        'kept',
      );
      expect(
        merge(
          did(edit, at: earlier),
          did(remove, at: later),
        ).dailyLogs.single.note,
        'kept',
      );
    });

    test('and on the other too: it is gone', () {
      expect(
        merge(did(remove, at: earlier), did(remove, at: later)).dailyLogs,
        isEmpty,
      );
    });

    test('a period deleted here and edited there is kept as edited', () {
      final merged = merge(
        did((d) => d.withoutPeriod(day1), at: later),
        did(
          (d) => d.withPeriod(PeriodEvent(startDate: day1, endDate: day3)),
          at: earlier,
        ),
      );
      expect(merged.periods.single.endDate, day3);
    });
  });

  group('everything else, item by item', () {
    test('shopping items by name', () {
      const milk = ShoppingItem(name: 'Milk');
      final from = base.withShoppingItem(milk);
      final merged = merge(
        did(
          (d) => d.withShoppingItem(const ShoppingItem(name: 'Tea')),
          at: earlier,
          from: from,
        ),
        did((d) => d.toggleBought('Milk'), at: later, from: from),
        from: from,
      );
      expect(
        {for (final s in merged.shopping) s.name: s.bought},
        {'Tea': false, 'Milk': true},
      );
    });

    test('shares by who they are with', () {
      Share share(String who, {bool notes = false}) => Share(
        recipientWebId: 'https://$who.example/#me',
        label: who,
        createdOn: day1,
        includeNotes: notes,
      );
      final from = base.withShare(share('ana'));
      final merged = merge(
        did((d) => d.withShare(share('ben')), at: earlier, from: from),
        did(
          (d) => d.withShare(share('ana', notes: true)),
          at: later,
          from: from,
        ),
        from: from,
      );
      expect(
        {for (final s in merged.shares) s.label: s.includeNotes},
        {'ana': true, 'ben': false},
      );
    });

    test('readings by day, the newer of two for the same day', () {
      TemperatureReading at(double c) =>
          TemperatureReading(date: day2, celsius: c);
      final merged = merge(
        did((d) => d.withReading(at(36.4)), at: earlier),
        did((d) => d.withReading(at(36.9)), at: later),
      );
      expect(merged.readings.single.celsius, 36.9);
    });

    test('the health profile is one piece: the newer one whole', () {
      final merged = merge(
        did(
          (d) => d.withProfile(HealthProfile(notes: 'from the phone')),
          at: later,
        ),
        did((d) => d.withProfile(HealthProfile(birthYear: 1990)), at: earlier),
      );
      expect(merged.profile.notes, 'from the phone');
      expect(merged.profile.birthYear, isNull);
    });

    test('the profile changed on the pod alone is taken', () {
      final merged = merge(
        did((d) => d.withDailyLog(log(day2)), at: later),
        did((d) => d.withProfile(HealthProfile(birthYear: 1990)), at: earlier),
      );
      expect(merged.profile.birthYear, 1990);
      expect(merged.dailyLogs, hasLength(2));
    });

    test('how the app is used, chosen on the pod alone, is taken', () {
      final merged = merge(
        untouched,
        did((d) => d.withMode(AppMode.partner), at: later),
      );
      expect(merged.mode, AppMode.partner);
    });

    test('the set-up guide put away on the pod alone stays away', () {
      final merged = merge(
        did((d) => d.withDailyLog(log(day2)), at: later),
        did((d) => d.withGuideDismissed(), at: earlier),
      );
      expect(merged.guideDismissed, isTrue);
      expect(merged.dailyLogs, hasLength(2));
    });

    test('the set-up guide put away on this device alone stays away', () {
      final merged = merge(
        did((d) => d.withGuideDismissed(), at: earlier),
        did((d) => d.withDailyLog(log(day2)), at: later),
      );
      expect(merged.guideDismissed, isTrue);
    });

    test("Today's GP note hidden on one device stays hidden", () {
      final merged = merge(
        did((d) => d.withDailyLog(log(day2)), at: later),
        did((d) => d.withBleedingCheckHidden(day2), at: earlier),
      );
      expect(merged.bleedingCheckHidden, day2);
      expect(merged.dailyLogs, hasLength(2));
    });
  });

  group('the times kept with the result', () {
    test('each piece keeps the time of the change that won', () {
      final device = did(
        (d) => d.withDailyLog(log(day1, note: 'here')).withDailyLog(log(day2)),
        at: earlier,
      );
      final pod = did(
        (d) => d.withDailyLog(log(day1, note: 'there')),
        at: later,
      );
      final merged = codec.merge(
        base: base,
        device: device.data,
        pod: pod.data,
        deviceEdits: device.edits,
        podEdits: pod.edits,
      );
      expect(merged.edits.values.toSet(), {earlier, later});
      expect(merged.edits, hasLength(2));
    });

    test('a piece that is gone keeps no time', () {
      final device = did((d) => d.withoutDailyLog(day1), at: later);
      final merged = codec.merge(
        base: base,
        device: device.data,
        pod: base,
        deviceEdits: device.edits,
        podEdits: const {},
      );
      expect(merged.edits, isEmpty);
    });
  });

  group('stamping a change', () {
    test('what changed or was added gets the time; the rest keeps its own', () {
      final first = codec.stamp(
        before: HealthData.empty,
        after: base,
        edits: {},
        at: earlier,
      );
      expect(first, hasLength(2));
      final second = codec.stamp(
        before: base,
        after: base
            .withDailyLog(log(day1, note: 'new'))
            .withDailyLog(log(day2)),
        edits: first,
        at: later,
      );
      expect(second, hasLength(3));
      expect(second.values.where((t) => t == later), hasLength(2));
      expect(second.values.where((t) => t == earlier), hasLength(1));
    });

    test('what was removed loses its time', () {
      final first = codec.stamp(
        before: HealthData.empty,
        after: base,
        edits: {},
        at: earlier,
      );
      final second = codec.stamp(
        before: base,
        after: base.withoutDailyLog(day1),
        edits: first,
        at: later,
      );
      expect(second, hasLength(1));
    });
  });

  group('the times in the document', () {
    test('are written with the data and read back', () {
      final edits = codec.stamp(
        before: HealthData.empty,
        after: base,
        edits: {},
        at: earlier,
      );
      final content = codec.encode(base, edits: edits);
      expect(codec.decode(content), base);
      expect(codec.decodeEdits(content), edits);
    });

    test('a document without them has none, and still reads', () {
      final content = codec.encode(base);
      expect(codec.decodeEdits(content), isEmpty);
      expect(codec.decode(content), base);
    });

    test('times that are not times are passed over', () {
      const content = '{"version": 8, "edited": {"a": 3, "b": "soon"}}';
      expect(codec.decodeEdits(content), isEmpty);
    });

    test('a document that is not one has none', () {
      expect(codec.decodeEdits('not json'), isEmpty);
      expect(codec.decodeEdits(''), isEmpty);
    });
  });

  test('with no known starting point, both sides are kept and nothing is '
      'dropped', () {
    final device = base.withDailyLog(log(day2));
    final pod = base.withDailyLog(log(day3));
    final merged = codec.merge(
      base: HealthData.empty,
      device: device,
      pod: pod,
      deviceEdits: const {},
      podEdits: const {},
    );
    expect(merged.data.dailyLogs.map((l) => l.date), [day1, day2, day3]);
    expect(merged.data.periods, hasLength(1));
  });
}
