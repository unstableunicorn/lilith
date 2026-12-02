// Help stays a tap away in the menu once the guide on Today is put away.

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/ui/components/app_menu.dart';
import 'package:lilith/ui/help/help_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/fake_pod_session_service.dart';
import '../../fakes/fake_settings_store.dart';
import '../../harness.dart';

void main() {
  Future<void> openMenu(WidgetTester tester) async {
    await tester.pumpWidget(
      harness(
        session: SessionRepository(
          FakePodSessionService(),
          FakeSettingsStore(),
        ),
        child: Scaffold(appBar: AppBar(actions: const [AppMenu()])),
      ),
    );
    await tester.tap(find.byKey(AppMenuKeys.button));
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, AppMenuAction action) =>
      tester.getTopLeft(find.byKey(AppMenuKeys.item(action))).dy;

  testWidgets('Help sits between Settings and About', (tester) async {
    await openMenu(tester);
    expect(find.byKey(AppMenuKeys.item(AppMenuAction.help)), findsOneWidget);
    expect(
      top(tester, AppMenuAction.help),
      greaterThan(top(tester, AppMenuAction.settings)),
    );
    expect(
      top(tester, AppMenuAction.help),
      lessThan(top(tester, AppMenuAction.about)),
    );
  });

  testWidgets('Help opens the Help page', (tester) async {
    await openMenu(tester);
    expect(find.byKey(AppMenuKeys.item(AppMenuAction.help)), findsOneWidget);
    await tester.tap(find.byKey(AppMenuKeys.item(AppMenuAction.help)));
    await tester.pumpAndSettle();
    expect(find.byType(HelpScreen), findsOneWidget);
  });
}
