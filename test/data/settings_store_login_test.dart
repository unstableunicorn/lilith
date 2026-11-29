import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/pod/pod_session_service.dart';
import 'package:lilith/data/settings_store.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/domain/pod_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final session = PodSession(
    webId: 'https://pod.example.org/me/profile/card#me',
    provider: PodProvider.unstableUnicorn,
  );
  late SharedPreferencesSettingsStore store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = SharedPreferencesSettingsStore();
  });

  test('remembers nobody until someone is written', () async {
    expect(await store.readSession(), isNull);
  });

  test('keeps who signed in until cleared', () async {
    await store.writeSession(session);
    expect(await store.readSession(), session);
    await store.clearSession();
    expect(await store.readSession(), isNull);
  });

  test('a corrupt stored login reads as nobody', () async {
    SharedPreferences.setMockInitialValues({
      SharedPreferencesSettingsStore.sessionKey: '{"webId": 3}',
    });
    expect(await store.readSession(), isNull);
  });

  test('keeps the protection until cleared', () async {
    expect(await store.readProtection(), isNull);
    for (final p in DataProtection.values) {
      await store.writeProtection(p);
      expect(await store.readProtection(), p);
    }
    await store.clearProtection();
    expect(await store.readProtection(), isNull);
  });

  test('a protection it does not know reads as none', () async {
    SharedPreferences.setMockInitialValues({
      SharedPreferencesSettingsStore.protectionKey: 'quantum',
    });
    expect(await store.readProtection(), isNull);
  });
}
