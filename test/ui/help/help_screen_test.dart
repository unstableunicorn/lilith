// Help: what to set up and where things are, each a tap away, for the way
// the person uses Lilith.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/data/setup_repository.dart';
import 'package:lilith/domain/app_mode.dart';
import 'package:lilith/domain/data_protection.dart';
import 'package:lilith/ui/help/help_screen.dart';
import 'package:lilith/ui/profile/profile_screen.dart';
import 'package:lilith/ui/reminders/reminders_screen.dart';
import 'package:lilith/ui/settings/settings_screen.dart';
import 'package:lilith/ui/shell/app_router.dart';
import 'package:lilith/ui/shell/shell_tabs.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/fake_browser_history.dart';
import '../../fakes/fake_pod_service.dart';
import '../../fakes/fake_pod_session_service.dart';
import '../../fakes/fake_pod_setup_service.dart';
import '../../fakes/fake_settings_store.dart';
import '../../harness.dart';

void main() {
  group('what there is to set up', () {
    test('someone who tracks has all four', () {
      expect(helpTopicsFor(AppMode.tracker), HelpTopic.values);
      expect(helpTopicsFor(AppMode.both), HelpTopic.values);
    });

    test('someone who only follows has no reminders or health profile', () {
      expect(helpTopicsFor(AppMode.partner), [
        HelpTopic.appLock,
        HelpTopic.sharing,
      ]);
    });
  });

  late FakeSettingsStore store;
  late SetupRepository setup;
  late HealthRepository health;
  late ShellTabs tabs;
  late FakeBrowserHistory history;

  setUp(() async {
    store = FakeSettingsStore();
    setup = SetupRepository(FakePodSetupService());
    await setup.inspect();
    health = HealthRepository(
      FakePodService(),
      protection: DataProtection.plain,
    );
    await health.load();
    tabs = ShellTabs();
    history = FakeBrowserHistory();
  });

  /// Help opened over a page standing in for the tabs, as the menu does,
  /// under the app's router in a browser.
  Future<void> pump(
    WidgetTester tester, {
    AppMode mode = AppMode.tracker,
  }) async {
    await health.apply((d) => d.withMode(mode));
    tabs.allow(shellTabsFor(mode));
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = AppRouterDelegate(
      tabs: tabs,
      history: history,
      child: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openHelp(context),
            child: const Text('Open help'),
          ),
        ),
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      harness(
        session: SessionRepository(FakePodSessionService(), store),
        setup: setup,
        health: health,
        tabs: tabs,
        child: Router(routerDelegate: router),
      ),
    );
    await tester.tap(find.text('Open help'));
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  testWidgets('someone who tracks sees all four, the tabs and the menu', (
    tester,
  ) async {
    await pump(tester);
    for (final topic in HelpTopic.values) {
      expect(find.byKey(HelpKeys.topic(topic)), findsOneWidget);
    }
    for (final tab in [
      ShellTab.log,
      ShellTab.history,
      ShellTab.relief,
      ShellTab.pod,
    ]) {
      expect(find.byKey(HelpKeys.tab(tab)), findsOneWidget);
    }
    expect(find.byKey(HelpKeys.tab(ShellTab.today)), findsNothing);
    expect(find.byKey(HelpKeys.menu), findsOneWidget);
    await expectAccessible(tester);
  });

  testWidgets('someone who only follows sees only what they have', (
    tester,
  ) async {
    await pump(tester, mode: AppMode.partner);
    expect(find.byKey(HelpKeys.topic(HelpTopic.appLock)), findsOneWidget);
    expect(find.byKey(HelpKeys.topic(HelpTopic.sharing)), findsOneWidget);
    expect(find.byKey(HelpKeys.topic(HelpTopic.reminders)), findsNothing);
    expect(find.byKey(HelpKeys.topic(HelpTopic.profile)), findsNothing);
    expect(find.byKey(HelpKeys.tab(ShellTab.learn)), findsOneWidget);
    expect(find.byKey(HelpKeys.tab(ShellTab.pod)), findsOneWidget);
    expect(find.byKey(HelpKeys.tab(ShellTab.log)), findsNothing);
    expect(find.byKey(HelpKeys.tab(ShellTab.history)), findsNothing);
  });

  for (final (topic, screen) in [
    (HelpTopic.appLock, SettingsScreen),
    (HelpTopic.reminders, RemindersScreen),
    (HelpTopic.profile, ProfileScreen),
  ]) {
    testWidgets('${topic.name} opens its screen over Help', (tester) async {
      await pump(tester);
      await tapKey(tester, HelpKeys.topic(topic));
      expect(find.byType(screen), findsOneWidget);
    });
  }

  testWidgets('sharing and following closes Help and shows the Pod tab', (
    tester,
  ) async {
    await pump(tester);
    await tapKey(tester, HelpKeys.topic(HelpTopic.sharing));
    expect(find.byType(HelpScreen), findsNothing);
    expect(tabs.current, ShellTab.pod);
    expect(history.backs, 0);
  });

  // Stepping the browser back for Help would land on the tab under it and
  // undo the switch (seen on the web, 2026-12-03).
  testWidgets('a tab closes Help and shows that tab, stepping the browser '
      'nothing back', (tester) async {
    await pump(tester);
    await tapKey(tester, HelpKeys.tab(ShellTab.history));
    expect(find.byType(HelpScreen), findsNothing);
    expect(tabs.current, ShellTab.history);
    expect(history.backs, 0);
  });
}
