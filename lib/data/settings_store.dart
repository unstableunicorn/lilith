// Small per-device settings that must exist before there is a pod to read.

import 'dart:convert';

import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/domain/app_lock.dart';
import 'package:lilith/domain/app_mode.dart';
import 'package:lilith/domain/contraception_reminders.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/day.dart';
import 'package:lilith/domain/page_settings.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:lilith/domain/reminder_setting.dart';
import 'package:lilith/domain/share.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class SettingsStore {
  /// The provider chosen at the last login, if any.
  Future<PodProvider?> readProvider();

  Future<void> writeProvider(PodProvider provider);

  /// An invite the app was opened with, kept until it has been acted on,
  /// since the login may leave and come back to the page in between.
  Future<ShareInvite?> readInvite();

  Future<void> writeInvite(ShareInvite invite);

  Future<void> clearInvite();

  /// The daily reminder as set on this device; off until set.
  Future<ReminderSetting> readReminder();

  Future<void> writeReminder(ReminderSetting setting);

  /// What the tabs show on this device; everything until set.
  Future<PageSettings> readPageSettings();

  Future<void> writePageSettings(PageSettings settings);

  /// The last day a late-period check-in was snoozed through, if any.
  Future<DateTime?> readSnoozedThrough();

  Future<void> writeSnoozedThrough(DateTime day);

  /// The pill, patch or ring state this phone keeps; empty until written.
  Future<DoseCache> readDoseCache();

  Future<void> writeDoseCache(DoseCache cache);

  /// The days "Nothing to report" was tapped on this phone and not yet
  /// written to the pod; none until written.
  Future<Set<DateTime>> readNothingDays();

  Future<void> writeNothingDays(Set<DateTime> days);

  /// The day "Period ended" was tapped on this phone, until the pod has
  /// it; none until written.
  Future<DateTime?> readPeriodEndedOn();

  Future<void> writePeriodEndedOn(DateTime? day);

  /// The app lock on this phone; off until a PIN is set.
  Future<AppLock> readAppLock();

  Future<void> writeAppLock(AppLock lock);

  /// How the person last signed in on this device uses the app, so the
  /// right tabs show before the pod has answered; none until known.
  Future<AppMode?> readMode();

  Future<void> writeMode(AppMode mode);

  Future<void> clearMode();

  /// Who is signed in on this device, so the app opens when the provider
  /// cannot be asked; nobody until someone signs in.
  Future<PodSession?> readSession();

  Future<void> writeSession(PodSession session);

  Future<void> clearSession();

  /// How that person's pod is protected, so the app opens when the pod
  /// cannot be looked at; none until set-up is done.
  Future<DataProtection?> readProtection();

  Future<void> writeProtection(DataProtection protection);

  Future<void> clearProtection();
}

class SharedPreferencesSettingsStore implements SettingsStore {
  static const String providerKey = 'pod_provider';
  static const String inviteKey = 'share_invite';
  static const String reminderKey = 'daily_reminder';
  static const String pageSettingsKey = 'page_settings';
  static const String snoozeKey = 'check_in_snoozed_through';
  static const String doseCacheKey = 'dose_cache';
  static const String nothingDaysKey = 'nothing_to_report';
  static const String periodEndedKey = 'period_ended_on';
  static const String appLockKey = 'app_lock';
  static const String modeKey = 'app_mode';
  static const String sessionKey = 'signed_in';
  static const String protectionKey = 'data_protection';

  @override
  Future<PodSession?> readSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(sessionKey);
    if (raw == null) return null;
    try {
      return PodSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writeSession(PodSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(sessionKey, jsonEncode(session.toJson()));
  }

  @override
  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(sessionKey);
  }

  @override
  Future<DataProtection?> readProtection() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(protectionKey);
    for (final p in DataProtection.values) {
      if (p.name == raw) return p;
    }
    return null;
  }

  @override
  Future<void> writeProtection(DataProtection protection) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(protectionKey, protection.name);
  }

  @override
  Future<void> clearProtection() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(protectionKey);
  }

  @override
  Future<AppMode?> readMode() async {
    final prefs = await SharedPreferences.getInstance();
    return AppMode.fromName(prefs.getString(modeKey));
  }

  @override
  Future<void> writeMode(AppMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(modeKey, mode.name);
  }

  @override
  Future<void> clearMode() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(modeKey);
  }

  @override
  Future<AppLock> readAppLock() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(appLockKey);
    if (raw == null) return const AppLock();
    try {
      final json = jsonDecode(raw);
      return json is Map<String, Object?>
          ? AppLock.fromJson(json)
          : const AppLock();
    } on FormatException {
      return const AppLock();
    }
  }

  @override
  Future<void> writeAppLock(AppLock lock) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(appLockKey, jsonEncode(lock.toJson()));
  }

  /// Written from a notification's own isolate too, so read fresh.
  @override
  Future<DoseCache> readDoseCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(doseCacheKey);
    if (raw == null) return const DoseCache();
    try {
      return DoseCache.fromJson(jsonDecode(raw));
    } on Object {
      return const DoseCache();
    }
  }

  @override
  Future<void> writeDoseCache(DoseCache cache) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(doseCacheKey, jsonEncode(cache.toJson()));
  }

  /// Written from a notification's own isolate too, so read fresh.
  @override
  Future<Set<DateTime>> readNothingDays() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(nothingDaysKey);
    if (raw == null) return {};
    try {
      return {
        for (final d in jsonDecode(raw) as List)
          if (DateTime.tryParse('$d') case final day?) dateOnly(day),
      };
    } on Object {
      return {};
    }
  }

  @override
  Future<void> writeNothingDays(Set<DateTime> days) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      nothingDaysKey,
      jsonEncode([for (final d in days) dateOnly(d).toIso8601String()]),
    );
  }

  /// Written from a notification's own isolate too, so read fresh.
  @override
  Future<DateTime?> readPeriodEndedOn() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(periodEndedKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  @override
  Future<void> writePeriodEndedOn(DateTime? day) async {
    final prefs = await SharedPreferences.getInstance();
    if (day == null) {
      await prefs.remove(periodEndedKey);
    } else {
      await prefs.setString(periodEndedKey, dateOnly(day).toIso8601String());
    }
  }

  /// A snooze is written from a notification's own isolate, so this one's
  /// cached copy is refreshed before reading it.
  @override
  Future<DateTime?> readSnoozedThrough() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(snoozeKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  @override
  Future<void> writeSnoozedThrough(DateTime day) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(snoozeKey, dateOnly(day).toIso8601String());
  }

  @override
  Future<PodProvider?> readProvider() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(providerKey);
    if (raw == null) return null;
    try {
      return PodProvider.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writeProvider(PodProvider provider) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(providerKey, jsonEncode(provider.toJson()));
  }

  @override
  Future<ShareInvite?> readInvite() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(inviteKey);
    if (raw == null) return null;
    final uri = Uri.tryParse(raw);
    return uri == null ? null : ShareInvite.fromUri(uri);
  }

  @override
  Future<void> writeInvite(ShareInvite invite) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(inviteKey, invite.toUri(Uri()).toString());
  }

  @override
  Future<void> clearInvite() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(inviteKey);
  }

  @override
  Future<ReminderSetting> readReminder() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(reminderKey);
    if (raw == null) return const ReminderSetting();
    try {
      return ReminderSetting.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return const ReminderSetting();
    }
  }

  @override
  Future<void> writeReminder(ReminderSetting setting) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(reminderKey, jsonEncode(setting.toJson()));
  }

  @override
  Future<PageSettings> readPageSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(pageSettingsKey);
    if (raw == null) return const PageSettings();
    try {
      return PageSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return const PageSettings();
    }
  }

  @override
  Future<void> writePageSettings(PageSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(pageSettingsKey, jsonEncode(settings.toJson()));
  }
}
