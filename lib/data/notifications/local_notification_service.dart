// NotificationService on Android and iOS through flutter_local_notifications.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:lilith/data/contraception_reminder_repository.dart';
import 'package:lilith/data/daily_reminder_answers.dart';
import 'package:lilith/data/notifications/notification_service.dart';
import 'package:lilith/data/period_reminder_repository.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/domain/contraception_reminders.dart';
import 'package:lilith/domain/period_reminders.dart';
import 'package:lilith/domain/reminder_setting.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Where a running app hears of a mark made in the background isolate.
const String _markedPort = 'lilith.doseMarked';

/// What a button that does not open the app does. [onMarked] tells a
/// running app that a mark is waiting to go to the pod.
Future<void> handleNotificationAction(
  NotificationResponse r, {
  required SettingsStore settings,
  required NotificationService notifications,
  required DateTime now,
  required void Function() onMarked,
}) async {
  final action = ReminderAction.values
      .where((a) => a.name == r.actionId)
      .firstOrNull;
  switch (action) {
    case ReminderAction.snooze:
      await snoozeCheckIn(settings, notifications, now: now);
    case ReminderAction.taken || ReminderAction.done:
      if (doseDayOf(r.payload) case final day?) {
        await markDoseDone(settings, notifications, day: day, now: now);
        onMarked();
      }
    case ReminderAction.nothing:
      await markNothingToReport(settings, now: now);
      onMarked();
    case ReminderAction.ended:
      await markPeriodEnded(settings, now: now);
      onMarked();
    case ReminderAction.later:
      await snoozeDaily(
        settings,
        notifications,
        now: now,
        duringPeriod: r.payload == duringPeriodPayload,
      );
    case ReminderAction.log || null:
      break;
  }
}

/// Runs in a fresh isolate the plugin starts when a button that does not
/// open the app is tapped, whether or not the app is running.
@pragma('vm:entry-point')
Future<void> onBackgroundNotificationAction(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  await handleNotificationAction(
    r,
    settings: SharedPreferencesSettingsStore(),
    notifications: LocalNotificationService(),
    now: DateTime.now(),
    onMarked: () => IsolateNameServer.lookupPortByName(_markedPort)?.send(null),
  );
}

class LocalNotificationService implements NotificationService {
  LocalNotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<ReminderAction> _opened = StreamController.broadcast();
  Future<void>? _ready;

  static const String _channel = 'reminders';

  /// The drawable the Android status bar shows.
  static const String androidIcon = 'ic_notification';

  /// Prepares the plugin once; every call waits for it. A button that
  /// launched the app is passed on once listeners are there.
  Future<void> _init() => _ready ??= () async {
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings(androidIcon),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: darwinCategories,
        ),
      ),
      onDidReceiveNotificationResponse: _tapped,
      onDidReceiveBackgroundNotificationResponse:
          onBackgroundNotificationAction,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.notificationResponse case final r?
        when launch!.didNotificationLaunchApp) {
      _tapped(r);
    }
  }();

  /// What a tap asks the open app to do, or null when it asks nothing of
  /// it: the "Log it" button, or the body of a reminder to log.
  static ReminderAction? opens(NotificationResponse r) {
    final button = r.actionId;
    final asksToLog = button == null || button.isEmpty
        ? tapOpensLog(r.id)
        : button == ReminderAction.log.name;
    return asksToLog ? ReminderAction.log : null;
  }

  void _tapped(NotificationResponse r) {
    if (opens(r) case final action?) {
      _opened.add(action);
    } else {
      unawaited(onBackgroundNotificationAction(r));
    }
  }

  Stream<void>? _marked;

  /// The running app's end of [_markedPort]; one per process.
  @override
  Stream<void> get marked => _marked ??= () {
    final port = ReceivePort();
    IsolateNameServer.removePortNameMapping(_markedPort);
    IsolateNameServer.registerPortWithName(port.sendPort, _markedPort);
    return port.asBroadcastStream();
  }();

  @override
  Stream<ReminderAction> get opened {
    unawaited(_init());
    return _opened.stream;
  }

  static AndroidNotificationAction _button(ReminderAction a) => switch (a) {
    ReminderAction.log => AndroidNotificationAction(
      a.name,
      'Log it',
      showsUserInterface: true,
      cancelNotification: true,
    ),
    ReminderAction.snooze => AndroidNotificationAction(
      a.name,
      'Snooze 1 day',
      cancelNotification: true,
    ),
    ReminderAction.taken => AndroidNotificationAction(
      a.name,
      'Taken',
      cancelNotification: true,
    ),
    ReminderAction.done => AndroidNotificationAction(
      a.name,
      'Done',
      cancelNotification: true,
    ),
    ReminderAction.nothing => AndroidNotificationAction(
      a.name,
      'Nothing to report',
      cancelNotification: true,
    ),
    ReminderAction.later => AndroidNotificationAction(
      a.name,
      'Snooze 1 hour',
      cancelNotification: true,
    ),
    ReminderAction.ended => AndroidNotificationAction(
      a.name,
      'Period ended',
      cancelNotification: true,
    ),
  };

  /// The iOS category that carries [actions], or null for none.
  static String? categoryFor(List<ReminderAction> actions) =>
      actions.isEmpty ? null : actions.map((a) => a.name).join('_');

  /// One iOS category per set of buttons in [reminderActionSets].
  static List<DarwinNotificationCategory> get darwinCategories => [
    for (final set in reminderActionSets)
      DarwinNotificationCategory(
        categoryFor(set)!,
        actions: [for (final a in set) _darwinButton(a)],
      ),
  ];

  static DarwinNotificationAction _darwinButton(ReminderAction a) =>
      switch (a) {
        ReminderAction.log => DarwinNotificationAction.plain(
          a.name,
          'Log it',
          options: const {DarwinNotificationActionOption.foreground},
        ),
        ReminderAction.snooze => DarwinNotificationAction.plain(
          a.name,
          'Snooze 1 day',
        ),
        ReminderAction.taken => DarwinNotificationAction.plain(a.name, 'Taken'),
        ReminderAction.done => DarwinNotificationAction.plain(a.name, 'Done'),
        ReminderAction.nothing => DarwinNotificationAction.plain(
          a.name,
          'Nothing to report',
        ),
        ReminderAction.later => DarwinNotificationAction.plain(
          a.name,
          'Snooze 1 hour',
        ),
        ReminderAction.ended => DarwinNotificationAction.plain(
          a.name,
          'Period ended',
        ),
      };

  /// How [reminder] is shown on each platform.
  static NotificationDetails detailsFor(Reminder reminder) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channel,
          'Reminders',
          channelDescription: 'Reminders about your period, shares and logging',
          icon: androidIcon,
          actions: [for (final a in reminder.actions) _button(a)],
        ),
        iOS: DarwinNotificationDetails(
          categoryIdentifier: categoryFor(reminder.actions),
        ),
      );

  @override
  bool get isAvailable => true;

  @override
  Future<bool> requestPermission() async {
    await _init();
    if (Platform.isAndroid) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await android?.requestNotificationsPermission() ?? false;
    }
    if (Platform.isIOS) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      return await ios?.requestPermissions(alert: true, sound: true) ?? false;
    }
    return false;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => Platform.isAndroid
      ? _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
      : null;

  /// iOS delivers on time without asking.
  @override
  Future<bool> canScheduleExact() async {
    await _init();
    if (!Platform.isAndroid) return true;
    return await _android?.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<bool> requestExact() async {
    await _init();
    if (!Platform.isAndroid) return true;
    await _android?.requestExactAlarmsPermission();
    return await canScheduleExact();
  }

  /// The instant is kept exact by scheduling in UTC: the device's local time
  /// zone database is not needed to say "this many seconds from now".
  @override
  Future<void> schedule(Reminder reminder) => _schedule(reminder, repeat: null);

  /// Repeats at the same time of day. The time is held in UTC, so the
  /// reminder drifts by an hour across a daylight-saving change until the
  /// app next runs and schedules it again.
  @override
  Future<void> scheduleDaily(Reminder reminder) =>
      _schedule(reminder, repeat: DateTimeComponents.time);

  Future<void> _schedule(
    Reminder reminder, {
    required DateTimeComponents? repeat,
  }) async {
    await _init();
    final now = DateTime.now();
    if (!reminder.at.isAfter(now)) return;
    final when = tz.TZDateTime.now(tz.UTC).add(reminder.at.difference(now));
    // Without the grant an exact alarm is dropped, so fall back.
    final exact = reminder.exact && await canScheduleExact();
    await _plugin.zonedSchedule(
      id: reminder.id,
      scheduledDate: when,
      title: reminder.title,
      body: reminder.body,
      notificationDetails: detailsFor(reminder),
      payload: reminder.payload,
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: repeat,
    );
  }

  @override
  Future<void> show(Reminder reminder) async {
    await _init();
    await _plugin.show(
      id: reminder.id,
      title: reminder.title,
      body: reminder.body,
      notificationDetails: detailsFor(reminder),
      payload: reminder.payload,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await _init();
    await _plugin.cancel(id: id);
  }
}
