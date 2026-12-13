import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/daily_reminder_answers.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/notifications/notification_service.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
import 'package:lilith/data/reminder_repository.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/period_event.dart';
import 'package:lilith/domain/reminder_setting.dart';

import '../fakes/fake_notification_service.dart';
import '../fakes/fake_pod_service.dart';
import '../fakes/fake_settings_store.dart';

void main() {
  const codec = HealthDocumentCodec();
  final today = DateTime(2026, 12, 13);
  final now = DateTime(2026, 12, 13, 7, 2);
  final started = DateTime(2026, 12, 11);

  late FakePodService pod;
  late FakeSettingsStore settings;
  late FakeNotificationService notifications;
  late HealthRepository health;
  late ReminderRepository reminders;
  late DailyReminderAnswers repo;

  Future<void> start(
    HealthData data, {
    Set<DateTime> marked = const {},
    DateTime? ended,
  }) async {
    pod = FakePodService();
    health = HealthRepository(pod, protection: DataProtection.plain);
    pod.documents[health.documentPath] = codec.encode(data);
    settings = FakeSettingsStore()
      ..nothingDays = {...marked}
      ..periodEndedOn = ended
      ..reminder = const ReminderSetting(enabled: true, hour: 7);
    notifications = FakeNotificationService();
    reminders = ReminderRepository(settings, notifications, now: () => now);
    await reminders.load();
    repo = DailyReminderAnswers(
      health,
      reminders,
      notifications,
      settings,
      now: () => now,
    );
    addTearDown(repo.dispose);
    await health.load();
    await repo.refresh();
  }

  group('from the notification, with or without the app', () {
    test('Nothing to report keeps today on this phone', () async {
      settings = FakeSettingsStore();
      await markNothingToReport(settings, now: now);
      expect(settings.nothingDays, {today});
    });

    test('Period ended keeps today on this phone', () async {
      settings = FakeSettingsStore();
      await markPeriodEnded(settings, now: now);
      expect(settings.periodEndedOn, today);
    });

    test('Snooze brings the daily reminder back in an hour, once', () async {
      settings = FakeSettingsStore()
        ..reminder = const ReminderSetting(enabled: true, hour: 7);
      notifications = FakeNotificationService();
      await snoozeDaily(settings, notifications, now: now);
      final later = notifications.scheduled[dailyLaterId];
      expect(later?.at, DateTime(2026, 12, 13, 8, 2));
      expect(later?.actions, dailyActions);
      expect(notifications.daily, isEmpty);
    });

    test('Snooze during a period keeps the period buttons', () async {
      settings = FakeSettingsStore()
        ..reminder = const ReminderSetting(enabled: true, hour: 7);
      notifications = FakeNotificationService();
      await snoozeDaily(settings, notifications, now: now, duringPeriod: true);
      expect(
        notifications.scheduled[dailyLaterId]?.actions,
        periodDailyActions,
      );
    });
  });

  group('Nothing to report', () {
    test('a marked day goes to the pod as checked in, and leaves the '
        'phone', () async {
      await start(HealthData(), marked: {today});
      expect(
        health.data.logFor(today),
        DailyLog(date: today, nothingToReport: true),
      );
      expect(settings.nothingDays, isEmpty);
    });

    test('a day with something logged keeps its log as it was', () async {
      final logged = DailyLog(date: today, painLevel: 3);
      await start(HealthData(dailyLogs: [logged]), marked: {today});
      expect(health.data.logFor(today), logged);
      expect(settings.nothingDays, isEmpty);
    });

    test('a period in progress is not ended', () async {
      final period = PeriodEvent(startDate: started);
      await start(HealthData(periods: [period]), marked: {today});
      expect(health.data.periods, [period]);
      expect(health.data.logFor(today)?.nothingToReport, isTrue);
    });

    test('the mark stays on the phone until the pod takes it', () async {
      await start(HealthData());
      pod.failWrites = const PodAccessException('403');
      settings.nothingDays = {today};
      await repo.refresh();
      expect(settings.nothingDays, {today});
      // The next change that reaches the pod carries the day with it.
      pod.failWrites = null;
      await health.apply(
        (d) => d.withDailyLog(
          DailyLog(date: DateTime(2026, 12, 12), painLevel: 1),
        ),
      );
      await repo.refresh();
      expect(settings.nothingDays, isEmpty);
      expect(health.data.logFor(today)?.nothingToReport, isTrue);
    });

    test('a mark made while the app runs goes at once', () async {
      await start(HealthData());
      settings.nothingDays = {today};
      notifications.mark();
      await pumpEventQueue();
      expect(health.data.logFor(today)?.nothingToReport, isTrue);
    });
  });

  group('Period ended', () {
    test(
      'ends the period in progress on that day, and leaves the phone',
      () async {
        await start(
          HealthData(periods: [PeriodEvent(startDate: started)]),
          ended: today,
        );
        expect(
          health.data.periods.single,
          PeriodEvent(startDate: started, endDate: today, ended: true),
        );
        expect(settings.periodEndedOn, isNull);
      },
    );

    test(
      'with no period in progress, changes nothing and is dropped',
      () async {
        final over = PeriodEvent(
          startDate: DateTime(2026, 11, 1),
          endDate: DateTime(2026, 11, 5),
          ended: true,
        );
        await start(HealthData(periods: [over]), ended: today);
        expect(health.data.periods, [over]);
        expect(settings.periodEndedOn, isNull);
      },
    );
  });

  group("the daily reminder's buttons", () {
    test('outside a period: Log it, Nothing to report, Snooze', () async {
      await start(HealthData());
      expect(notifications.daily[dailyReminderId]?.actions, dailyActions);
    });

    test(
      'during a period: Log it, Snooze, Period ended; back once it ends',
      () async {
        await start(HealthData(periods: [PeriodEvent(startDate: started)]));
        expect(
          notifications.daily[dailyReminderId]?.actions,
          periodDailyActions,
        );
        settings.periodEndedOn = today;
        notifications.mark();
        await pumpEventQueue();
        expect(notifications.daily[dailyReminderId]?.actions, dailyActions);
      },
    );

    test('switch when a period is logged in the app', () async {
      await start(HealthData());
      await health.apply((d) => d.withPeriod(PeriodEvent(startDate: today)));
      await pumpEventQueue();
      expect(notifications.daily[dailyReminderId]?.actions, periodDailyActions);
    });
  });
}
