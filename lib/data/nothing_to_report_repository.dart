// "Nothing to report" and "Snooze 1 hour" on the daily reminder: what the
// buttons do without the app, and sending the days marked to the pod.

import 'dart:async';

import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/notifications/notification_service.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/day.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/reminder_setting.dart';

class NothingToReportRepository {
  NothingToReportRepository(this._health, this._notifications, this._settings) {
    _health.addListener(_changed);
    _marked = _notifications.marked.listen((_) => _changed());
  }

  final HealthRepository _health;
  final NotificationService _notifications;
  final SettingsStore _settings;
  late final StreamSubscription<void> _marked;

  Future<void> _last = Future.value();

  void _changed() => unawaited(refresh());

  /// Writes the days marked on this phone to the pod; they stay on the
  /// phone until the write succeeds. Calls run one after another.
  Future<void> refresh() => _last = _last.then((_) => _send());

  Future<void> _send() async {
    if (!_health.isLoaded) return;
    final days = await _settings.readNothingDays();
    if (days.isEmpty) return;
    await _health.apply((d) => _withNothing(d, days));
    if (_health.error != null) return;
    final left = await _settings.readNothingDays();
    await _settings.writeNothingDays(left.difference(days));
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

/// What "Snooze 1 hour" does: the daily reminder once more, an hour on.
Future<void> snoozeDaily(
  SettingsStore settings,
  NotificationService notifications, {
  required DateTime now,
}) async {
  final setting = await settings.readReminder();
  await notifications.schedule(laterReminder(setting, now: now));
}
