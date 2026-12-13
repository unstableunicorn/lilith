import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/notifications/notification_service.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/period_reminders.dart';
import 'package:lilith/domain/reminder_setting.dart';

void main() {
  final day = DateTime(2026, 12, 13);

  group('a day with nothing to report', () {
    test('is kept, and round-trips through JSON', () {
      final log = DailyLog(date: day, nothingToReport: true);
      expect(log.isEmpty, isFalse);
      expect(DailyLog.fromJson(log.toJson()), log);
      expect(log.toJson()['nothingToReport'], isTrue);
    });

    test('is absent from older logs and not written when false', () {
      final log = DailyLog(date: day, flow: FlowIntensity.light);
      expect(log.nothingToReport, isFalse);
      expect(log.toJson().containsKey('nothingToReport'), isFalse);
      expect(
        DailyLog.fromJson({'date': day.toIso8601String()}).nothingToReport,
        isFalse,
      );
    });

    test('differs from an empty day, and copyWith keeps or sets it', () {
      final quiet = DailyLog(date: day, nothingToReport: true);
      expect(quiet, isNot(DailyLog(date: day)));
      expect(quiet.copyWith(painLevel: 2).nothingToReport, isTrue);
      expect(DailyLog(date: day).copyWith(nothingToReport: true), quiet);
    });
  });

  group('the daily reminder', () {
    final now = DateTime(2026, 12, 13, 9);
    const setting = ReminderSetting(enabled: true, hour: 7);

    test('offers Log it, Nothing to report and Snooze', () {
      expect(setting.reminderAfter(now).actions, dailyActions);
      expect(dailyActions, [
        ReminderAction.log,
        ReminderAction.nothing,
        ReminderAction.later,
      ]);
      expect(reminderActionSets, contains(dailyActions));
    });

    test('leads with the day, not temperature', () {
      final body = setting.reminderAfter(now).body.toLowerCase();
      expect(body, isNot(contains('temperature')));
      expect(body, contains('nothing to report'));
    });

    test('snoozed, comes back once an hour later with the same buttons', () {
      final later = laterReminder(setting, now: now);
      expect(later.at, DateTime(2026, 12, 13, 10));
      expect(later.id, dailyLaterId);
      expect(later.id, isNot(dailyReminderId));
      expect(later.actions, dailyActions);
      expect(later.title, setting.reminderAfter(now).title);
      expect(later.body, setting.reminderAfter(now).body);
    });

    test('snoozed, a tap on it still opens Log', () {
      expect(tapOpensLog(dailyLaterId), isTrue);
    });

    group('during a period', () {
      final during = setting.reminderAfter(now, duringPeriod: true);

      test('offers Log it, Snooze and Period ended', () {
        expect(during.actions, periodDailyActions);
        expect(periodDailyActions, [
          ReminderAction.log,
          ReminderAction.later,
          ReminderAction.ended,
        ]);
        expect(reminderActionSets, contains(periodDailyActions));
      });

      test('says so, and carries it for a snooze', () {
        expect(during.body.toLowerCase(), contains('period ended'));
        expect(during.payload, duringPeriodPayload);
        expect(setting.reminderAfter(now).payload, isNull);
      });

      test('snoozed, keeps its buttons and text', () {
        final later = laterReminder(setting, now: now, duringPeriod: true);
        expect(later.actions, periodDailyActions);
        expect(later.body, during.body);
        expect(later.payload, duringPeriodPayload);
      });
    });
  });
}
