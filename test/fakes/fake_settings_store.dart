import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/domain/app_lock.dart';
import 'package:lilith/domain/app_mode.dart';
import 'package:lilith/domain/contraception_reminders.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/page_settings.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:lilith/domain/reminder_setting.dart';
import 'package:lilith/domain/share.dart';

/// Settings kept in memory for a test.
class FakeSettingsStore implements SettingsStore {
  PodProvider? provider;
  ShareInvite? invite;
  ReminderSetting reminder = const ReminderSetting();
  PageSettings pageSettings = const PageSettings();
  DateTime? snoozedThrough;
  DoseCache doseCache = const DoseCache();
  AppLock appLock = const AppLock();
  AppMode? mode;
  PodSession? session;
  DataProtection? protection;

  @override
  Future<PodSession?> readSession() async => session;

  @override
  Future<void> writeSession(PodSession session) async => this.session = session;

  @override
  Future<void> clearSession() async => session = null;

  @override
  Future<DataProtection?> readProtection() async => protection;

  @override
  Future<void> writeProtection(DataProtection protection) async =>
      this.protection = protection;

  @override
  Future<void> clearProtection() async => protection = null;

  @override
  Future<AppMode?> readMode() async => mode;

  @override
  Future<void> writeMode(AppMode mode) async => this.mode = mode;

  @override
  Future<void> clearMode() async => mode = null;

  @override
  Future<AppLock> readAppLock() async => appLock;

  @override
  Future<void> writeAppLock(AppLock lock) async => appLock = lock;

  @override
  Future<DoseCache> readDoseCache() async => doseCache;

  @override
  Future<void> writeDoseCache(DoseCache cache) async => doseCache = cache;

  Set<DateTime> nothingDays = {};
  DateTime? periodEndedOn;

  @override
  Future<DateTime?> readPeriodEndedOn() async => periodEndedOn;

  @override
  Future<void> writePeriodEndedOn(DateTime? day) async => periodEndedOn = day;

  @override
  Future<Set<DateTime>> readNothingDays() async => {...nothingDays};

  @override
  Future<void> writeNothingDays(Set<DateTime> days) async =>
      nothingDays = {...days};

  @override
  Future<DateTime?> readSnoozedThrough() async => snoozedThrough;

  @override
  Future<void> writeSnoozedThrough(DateTime day) async => snoozedThrough = day;

  @override
  Future<PodProvider?> readProvider() async => provider;

  @override
  Future<void> writeProvider(PodProvider provider) async =>
      this.provider = provider;

  @override
  Future<ShareInvite?> readInvite() async => invite;

  @override
  Future<void> writeInvite(ShareInvite invite) async => this.invite = invite;

  @override
  Future<void> clearInvite() async => invite = null;

  @override
  Future<ReminderSetting> readReminder() async => reminder;

  @override
  Future<void> writeReminder(ReminderSetting setting) async =>
      reminder = setting;

  @override
  Future<PageSettings> readPageSettings() async => pageSettings;

  @override
  Future<void> writePageSettings(PageSettings settings) async =>
      pageSettings = settings;
}
