import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/notifications/local_notification_service.dart';
import 'package:lilith/data/notifications/notification_service.dart';
import 'package:lilith/domain/contraception_reminders.dart';
import 'package:lilith/domain/period_reminders.dart';
import 'package:lilith/domain/reminder_setting.dart';

import '../../fakes/fake_notification_service.dart';
import '../../fakes/fake_settings_store.dart';

void main() {
  Reminder reminder(List<ReminderAction> actions) => Reminder(
    id: 15,
    at: DateTime(2026, 6, 24, 8),
    title: 'Title',
    body: 'Body',
    actions: actions,
  );

  group('the daily buttons, handled without the app', () {
    final now = DateTime(2026, 12, 13, 7, 1);
    NotificationResponse tap(ReminderAction a) => NotificationResponse(
      notificationResponseType:
          NotificationResponseType.selectedNotificationAction,
      id: dailyReminderId,
      actionId: a.name,
    );

    test('Nothing to report keeps today and tells the running app', () async {
      final settings = FakeSettingsStore();
      final notifications = FakeNotificationService();
      var told = 0;
      await handleNotificationAction(
        tap(ReminderAction.nothing),
        settings: settings,
        notifications: notifications,
        now: now,
        onMarked: () => told++,
      );
      expect(settings.nothingDays, {DateTime(2026, 12, 13)});
      expect(told, 1);
      expect(notifications.scheduled, isEmpty);
    });

    test('Snooze 1 hour schedules it again, and keeps no day', () async {
      final settings = FakeSettingsStore()
        ..reminder = const ReminderSetting(enabled: true, hour: 7);
      final notifications = FakeNotificationService();
      await handleNotificationAction(
        tap(ReminderAction.later),
        settings: settings,
        notifications: notifications,
        now: now,
        onMarked: () {},
      );
      expect(notifications.scheduled[dailyLaterId]?.at, now.add(dailySnooze));
      expect(settings.nothingDays, isEmpty);
    });

    test('Period ended keeps today and tells the running app', () async {
      final settings = FakeSettingsStore();
      var told = 0;
      await handleNotificationAction(
        tap(ReminderAction.ended),
        settings: settings,
        notifications: FakeNotificationService(),
        now: now,
        onMarked: () => told++,
      );
      expect(settings.periodEndedOn, DateTime(2026, 12, 13));
      expect(told, 1);
    });

    test('Snooze 1 hour during a period keeps the period buttons', () async {
      final settings = FakeSettingsStore()
        ..reminder = const ReminderSetting(enabled: true, hour: 7);
      final notifications = FakeNotificationService();
      await handleNotificationAction(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          id: dailyReminderId,
          actionId: ReminderAction.later.name,
          payload: duringPeriodPayload,
        ),
        settings: settings,
        notifications: notifications,
        now: now,
        onMarked: () {},
      );
      expect(
        notifications.scheduled[dailyLaterId]?.actions,
        periodDailyActions,
      );
    });

    test('Period ended reads as such and does not open the app', () {
      final android = LocalNotificationService.detailsFor(
        reminder(periodDailyActions),
      ).android?.actions;
      final ended = android?.singleWhere(
        (a) => a.id == ReminderAction.ended.name,
      );
      expect(ended?.title, 'Period ended');
      expect(ended?.showsUserInterface, isFalse);
      final ios = [
        for (final c in LocalNotificationService.darwinCategories)
          for (final a in c.actions)
            if (a.identifier == ReminderAction.ended.name) a,
      ].first;
      expect(ios.title, 'Period ended');
      expect(
        ios.options,
        isNot(contains(DarwinNotificationActionOption.foreground)),
      );
    });
  });

  test('Android shows the white mark, not the launcher icon', () {
    expect(LocalNotificationService.androidIcon, 'ic_notification');
    expect(
      LocalNotificationService.detailsFor(reminder(const [])).android?.icon,
      'ic_notification',
    );
  });

  test('iOS registers a category for each set of buttons, with them', () {
    final categories = LocalNotificationService.darwinCategories;
    expect(categories, isNotEmpty);
    expect(categories, hasLength(reminderActionSets.length));
    for (final set in reminderActionSets) {
      final id = LocalNotificationService.categoryFor(set);
      final category = categories.singleWhere((c) => c.identifier == id);
      expect(
        [for (final a in category.actions) a.identifier],
        [for (final a in set) a.name],
      );
    }
  });

  test('on iOS only "Log it" opens the app', () {
    final actions = {
      for (final c in LocalNotificationService.darwinCategories)
        for (final a in c.actions) a.identifier: a.options,
    };
    expect(
      actions[ReminderAction.log.name],
      contains(DarwinNotificationActionOption.foreground),
    );
    expect(
      actions[ReminderAction.snooze.name],
      isNot(contains(DarwinNotificationActionOption.foreground)),
    );
  });

  test('the daily buttons read Nothing to report and Snooze 1 hour, and '
      'neither opens the app', () {
    final android = {
      for (final a
          in LocalNotificationService.detailsFor(reminder(dailyActions))
                  .android
                  ?.actions ??
              const <AndroidNotificationAction>[])
        a.id: a,
    };
    final ios = {
      for (final c in LocalNotificationService.darwinCategories)
        for (final a in c.actions) a.identifier: a,
    };
    for (final (action, label) in [
      (ReminderAction.nothing, 'Nothing to report'),
      (ReminderAction.later, 'Snooze 1 hour'),
    ]) {
      expect(android[action.name]?.title, label);
      expect(android[action.name]?.showsUserInterface, isFalse);
      expect(ios[action.name]?.title, label);
      expect(
        ios[action.name]?.options,
        isNot(contains(DarwinNotificationActionOption.foreground)),
      );
      expect(
        LocalNotificationService.opens(
          NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            id: dailyReminderId,
            actionId: action.name,
          ),
        ),
        isNull,
      );
    }
  });

  test("a reminder's buttons reach both platforms", () {
    const both = [ReminderAction.log, ReminderAction.snooze];
    final details = LocalNotificationService.detailsFor(reminder(both));
    expect(
      details.iOS?.categoryIdentifier,
      LocalNotificationService.categoryFor(both),
    );
    expect(
      [
        for (final a
            in details.android?.actions ?? const <AndroidNotificationAction>[])
          a.id,
      ],
      [for (final a in both) a.name],
    );
  });

  test('a reminder without buttons has no category', () {
    final details = LocalNotificationService.detailsFor(reminder(const []));
    expect(details.iOS?.categoryIdentifier, isNull);
    expect(details.android?.actions, isEmpty);
  });

  group('what a tap asks of the open app', () {
    NotificationResponse body(int id) => NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      id: id,
    );
    NotificationResponse button(int id, ReminderAction a) =>
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          id: id,
          actionId: a.name,
        );

    test('the daily reminder itself opens Log', () {
      expect(
        LocalNotificationService.opens(body(dailyReminderId)),
        ReminderAction.log,
      );
    });

    test('a pill, patch or ring reminder itself opens Log, and its Taken '
        'button still works without the app', () {
      expect(
        LocalNotificationService.opens(body(contraceptionReminderBaseId)),
        ReminderAction.log,
      );
      expect(
        LocalNotificationService.opens(
          button(contraceptionReminderBaseId, ReminderAction.taken),
        ),
        isNull,
      );
    });

    test('the "Log it" button opens Log, whatever the reminder', () {
      expect(
        LocalNotificationService.opens(
          button(checkInReminderId, ReminderAction.log),
        ),
        ReminderAction.log,
      );
      expect(
        LocalNotificationService.opens(button(999, ReminderAction.log)),
        ReminderAction.log,
      );
    });

    test('a reminder that asks for nothing to be logged opens nothing', () {
      expect(LocalNotificationService.opens(body(testReminderId)), isNull);
    });

    test('a button that works without the app opens nothing, even on a '
        'reminder whose body would', () {
      expect(
        LocalNotificationService.opens(
          button(checkInReminderId, ReminderAction.snooze),
        ),
        isNull,
      );
      expect(
        LocalNotificationService.opens(
          button(dailyReminderId, ReminderAction.taken),
        ),
        isNull,
      );
    });
  });
}
