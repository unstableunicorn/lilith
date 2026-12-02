import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/ui/shell/app_router.dart';
import 'package:lilith/ui/shell/shell_tabs.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/fake_browser_history.dart';

const _open = Key('open');
const _close = Key('close');
const _page = Key('page');
const _menu = Key('menu');
const _menuOpen = Key('menuOpen');

/// Stands in for the app: shows the tab, opens and closes a page.
class _Shell extends StatelessWidget {
  const _Shell(this.tabs);

  final ShellTabs tabs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tabs,
    builder: (context, _) => Scaffold(
      body: Column(
        children: [
          Text(key: Key('tab.${tabs.current.name}'), tabs.current.name),
          for (final t in ShellTab.values)
            TextButton(
              key: Key('show.${t.name}'),
              onPressed: () => tabs.show(t),
              child: Text(t.name),
            ),
          TextButton(
            key: _open,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  key: _page,
                  body: TextButton(
                    key: _close,
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('close'),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
          TextButton(
            key: _menu,
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialog) => Dialog(
                child: TextButton(
                  key: _menuOpen,
                  onPressed: () {
                    Navigator.of(dialog).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(key: _page),
                      ),
                    );
                  },
                  child: const Text('open from menu'),
                ),
              ),
            ),
            child: const Text('menu'),
          ),
        ],
      ),
    ),
  );
}

void main() {
  late ShellTabs tabs;
  late FakeBrowserHistory history;
  late List<(String, bool)> reported;
  late AppRouterDelegate router;

  Future<void> pump(WidgetTester tester, {bool web = true}) async {
    tabs = ShellTabs();
    history = FakeBrowserHistory(isActive: web);
    reported = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        if (call.method == 'routeInformationUpdated') {
          final args = call.arguments as Map;
          reported.add((args['uri'] as String, args['replace'] as bool));
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
    final delegate = AppRouterDelegate(
      tabs: tabs,
      history: history,
      child: _Shell(tabs),
    );
    router = delegate;
    addTearDown(delegate.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerDelegate: delegate,
        routeInformationParser: const AppLocationParser(),
      ),
    );
    await tester.pumpAndSettle();
    reported.clear();
  }

  Future<void> browserGoesTo(WidgetTester tester, String location) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      SystemChannels.navigation.codec.encodeMethodCall(
        MethodCall('pushRouteInformation', {
          'location': location,
          'state': null,
        }),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  bool onTab(ShellTab t) =>
      find.byKey(Key('tab.${t.name}')).evaluate().isNotEmpty;
  bool pageOpen() => find.byKey(_page).evaluate().isNotEmpty;

  group('openLog', () {
    final day = DateTime(2026, 6, 10);

    testWidgets('closes the page on top and shows Log on the day', (
      tester,
    ) async {
      await pump(tester, web: false);
      await tap(tester, _open);
      expect(pageOpen(), isTrue);
      router.openLog(day);
      await tester.pumpAndSettle();
      expect(pageOpen(), isFalse);
      expect(onTab(ShellTab.log), isTrue);
      expect(tabs.logDate, day);
    });

    testWidgets('closes every page, however many are open', (tester) async {
      await pump(tester, web: false);
      await tap(tester, _open);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(key: Key('second')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('second')), findsOneWidget);
      router.openLog(day);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('second')), findsNothing);
      expect(pageOpen(), isFalse);
      expect(onTab(ShellTab.log), isTrue);
    });

    testWidgets('closes a menu or dialog too', (tester) async {
      await pump(tester, web: false);
      await tap(tester, _menu);
      expect(find.byKey(_menuOpen), findsOneWidget);
      router.openLog(day);
      await tester.pumpAndSettle();
      expect(find.byKey(_menuOpen), findsNothing);
      expect(onTab(ShellTab.log), isTrue);
    });

    testWidgets('with nothing on top just shows Log', (tester) async {
      await pump(tester, web: false);
      router.openLog(day);
      await tester.pumpAndSettle();
      expect(onTab(ShellTab.log), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  // A link on a page, such as Help's, that goes to a tab.
  group('showTab', () {
    testWidgets('closes the page and shows the tab', (tester) async {
      await pump(tester);
      await tap(tester, _open);
      router.showTab(ShellTab.history);
      await tester.pumpAndSettle();
      expect(pageOpen(), isFalse);
      expect(onTab(ShellTab.history), isTrue);
    });

    testWidgets('on the web the tab takes the entry of the page, stepping '
        'nothing back', (tester) async {
      await pump(tester);
      await tap(tester, _open);
      reported.clear();
      router.showTab(ShellTab.history);
      await tester.pumpAndSettle();
      expect(history.backs, 0);
      expect(reported, [('/history', true)]);
    });

    testWidgets('with no page open it is a tab switch like any other', (
      tester,
    ) async {
      await pump(tester);
      router.showTab(ShellTab.history);
      await tester.pumpAndSettle();
      expect(onTab(ShellTab.history), isTrue);
      expect(reported, [('/history', false)]);
    });

    testWidgets('off the web it closes the page and shows the tab', (
      tester,
    ) async {
      await pump(tester, web: false);
      await tap(tester, _open);
      router.showTab(ShellTab.history);
      await tester.pumpAndSettle();
      expect(pageOpen(), isFalse);
      expect(onTab(ShellTab.history), isTrue);
      expect(history.backs, 0);
    });
  });

  testWidgets('a tab switch adds a browser entry for the tab', (tester) async {
    await pump(tester);
    await tap(tester, const Key('show.history'));
    expect(reported, [('/history', false)]);
  });

  testWidgets('browser back returns to the previous tab, adding nothing', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, const Key('show.history'));
    reported.clear();
    await browserGoesTo(tester, '/today');
    expect(onTab(ShellTab.today), isTrue);
    expect(reported.where((r) => !r.$2), isEmpty);
  });

  testWidgets('opening a page adds an entry, and browser back closes it', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, _open);
    expect(reported, [('/today/1', false)]);
    reported.clear();
    await browserGoesTo(tester, '/today');
    expect(pageOpen(), isFalse);
    expect(reported.where((r) => !r.$2), isEmpty);
    expect(history.backs, 0);
  });

  testWidgets('a menu or dialog adds no entry and closing it steps nothing '
      'back', (tester) async {
    await pump(tester);
    await tap(tester, _menu);
    expect(reported, isEmpty);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    expect(history.backs, 0);
    expect(reported, isEmpty);
  });

  testWidgets('a page opened from a menu stays open with its own entry', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, _menu);
    await tap(tester, _menuOpen);
    expect(pageOpen(), isTrue);
    expect(history.backs, 0);
    expect(reported, [('/today/1', false)]);
  });

  testWidgets('browser back can close a page and change tab at once', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, const Key('show.log'));
    await tap(tester, _open);
    await browserGoesTo(tester, '/today');
    expect(pageOpen(), isFalse);
    expect(onTab(ShellTab.today), isTrue);
  });

  testWidgets('closing a page in the app steps the browser back instead', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, _open);
    reported.clear();
    await tap(tester, _close);
    expect(history.backs, 1);
    expect(reported, isEmpty);
    await browserGoesTo(tester, '/today');
    expect(onTab(ShellTab.today), isTrue);
    expect(reported.where((r) => !r.$2), isEmpty);
  });

  testWidgets('browser forward to a closed page keeps the app as it is', (
    tester,
  ) async {
    await pump(tester);
    await browserGoesTo(tester, '/today/1');
    expect(pageOpen(), isFalse);
    expect(onTab(ShellTab.today), isTrue);
  });

  testWidgets('the app opens on the tab its address names', (tester) async {
    await pump(tester);
    await browserGoesTo(tester, '/relief');
    expect(onTab(ShellTab.relief), isTrue);
  });

  testWidgets('off the web, closing a page reports where the app is', (
    tester,
  ) async {
    await pump(tester, web: false);
    await tap(tester, _open);
    reported.clear();
    await tap(tester, _close);
    expect(history.backs, 0);
    expect(reported.last.$1, '/today');
  });

  testWidgets('the Android back button closes a page, then leaves', (
    tester,
  ) async {
    await pump(tester, web: false);
    await tap(tester, _open);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(pageOpen(), isFalse);
    expect(await tester.binding.handlePopRoute(), isFalse);
  });
}
