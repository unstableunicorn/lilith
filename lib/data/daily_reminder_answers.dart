// The buttons on the daily reminder that work without the app: "Nothing
// to report", "Period ended" and "Snooze 1 hour". What each does on the
// phone, sending the answers to the pod, and keeping the reminder's
// buttons in step with whether a period is in progress.

import 'dart:async';

import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/notifications/notification_service.dart';
import 'package:lilith/data/reminder_repository.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/day.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/reminder_setting.dart';

class DailyReminderAnswers {
  DailyReminderAnswers(
    this._health,
    this._reminders,
    this._notifications,
    this._settings, {
    this.now = DateTime.now,
  }) {
    _health.addListener(_changed);
    _marked = _notifications.marked.listen((_) => _changed());
  }

  final HealthRepository _health;
  final ReminderRepository _reminders;
  final NotificationService _notifications;
  final SettingsStore _settings;
  late final StreamSubscription<void> _marked;

  /// The clock, injected so tests pick the day.
  final DateTime Function() now;

  Future<void> _last = Future.value();

  void _changed() => unawaited(refresh());

  /// Writes the answers kept on this phone to the pod, where they stay
  /// until the write succeeds, then sets the reminder's buttons. Calls run
  /// one after another.
  Future<void> refresh() => _last = _last.then((_) async {
    if (!_health.isLoaded) return;
    await _sendNothing();
    await _sendEnded();
    final latest = _health.data.periods.lastOrNull;
    await _reminders.setDuringPeriod(
      during: latest?.inProgressOn(now()) ?? false,
    );
  });

  Future<void> _sendNothing() async {
    final days = await _settings.readNothingDays();
    if (days.isEmpty) return;
    await _health.apply((d) => _withNothing(d, days));
    if (_health.error != null) return;
    final left = await _settings.readNothingDays();
    await _settings.writeNothingDays(left.difference(days));
  }

  // A day with no period in progress has nothing to end; it is dropped.
  Future<void> _sendEnded() async {
    final day = await _settings.readPeriodEndedOn();
    if (day == null) return;
    final p = _health.data.periods.lastOrNull;
    if (p != null && p.inProgressOn(day)) {
      await _health.apply(
        (d) => d.withPeriod(p.copyWith(endDate: day, ended: true)),
      );
      if (_health.error != null) return;
    }
    await _settings.writePeriodEndedOn(null);
  }

  void dispose() {
    unawaited(_marked.cancel());
    _health.removeListener(_changed);
  }
}

/// [data] with each of [days] checked in. A day that has its own log keeps
/// it, and no period is touched.
HealthData _withNothing(HealthData data, Set<DateTime> days) {
  var next = data;
  for (final day in days) {
    if (next.logFor(day) != null) continue;
    next = next.withDailyLog(DailyLog(date: day, nothingToReport: true));
  }
  return next;
}

/// What "Nothing to report" does, with or without the app open: today is
/// kept on this phone until it reaches the pod.
Future<void> markNothingToReport(
  SettingsStore settings, {
  required DateTime now,
}) async {
  final days = await settings.readNothingDays();
  await settings.writeNothingDays({...days, dateOnly(now)});
}

/// What "Period ended" does: today, kept on this phone until the period
/// in progress is ended on it in the pod.
Future<void> markPeriodEnded(SettingsStore settings, {required DateTime now}) =>
    settings.writePeriodEndedOn(dateOnly(now));

/// What "Snooze 1 hour" does: the daily reminder once more, an hour on,
/// with the buttons it had.
Future<void> snoozeDaily(
  SettingsStore settings,
  NotificationService notifications, {
  required DateTime now,
  bool duringPeriod = false,
}) async {
  final setting = await settings.readReminder();
  await notifications.schedule(
    laterReminder(setting, now: now, duringPeriod: duringPeriod),
  );
}
