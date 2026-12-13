import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/nothing_to_report_repository.dart';
import 'package:lilith/data/pod/health_document_codec.dart';
import 'package:lilith/data/pod/pod_service.dart';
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

  late FakePodService pod;
  late FakeSettingsStore settings;
  late FakeNotificationService notifications;
  late HealthRepository health;
  late NothingToReportRepository repo;

  Future<void> start(HealthData data, {Set<DateTime> marked = const {}}) async {
    pod = FakePodService();
    health = HealthRepository(pod, protection: DataProtection.plain);
    pod.documents[health.documentPath] = codec.encode(data);
    settings = FakeSettingsStore()..nothingDays = {...marked};
    notifications = FakeNotificationService();
    repo = NothingToReportRepository(health, notifications, settings);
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

    test('Snooze brings the daily reminder back in an hour, once', () async {
      settings = FakeSettingsStore()
        ..reminder = const ReminderSetting(enabled: true, hour: 7);
      notifications = FakeNotificationService();
      await snoozeDaily(settings, notifications, now: now);
      expect(
        notifications.scheduled[dailyLaterId]?.at,
        DateTime(2026, 12, 13, 8, 2),
      );
      expect(notifications.daily, isEmpty);
    });
  });

  test(
    'a marked day goes to the pod as checked in, and leaves the phone',
    () async {
      await start(HealthData(), marked: {today});
      expect(
        health.data.logFor(today),
        DailyLog(date: today, nothingToReport: true),
      );
      expect(settings.nothingDays, isEmpty);
    },
  );

  test('a day with something logged keeps its log as it was', () async {
    final logged = DailyLog(date: today, painLevel: 3);
    await start(HealthData(dailyLogs: [logged]), marked: {today});
    expect(health.data.logFor(today), logged);
    expect(settings.nothingDays, isEmpty);
  });

  test('a period in progress is not ended', () async {
    final period = PeriodEvent(startDate: DateTime(2026, 12, 11));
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
      (d) =>
          d.withDailyLog(DailyLog(date: DateTime(2026, 12, 12), painLevel: 1)),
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
}
