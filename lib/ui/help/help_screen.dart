// Help: how to set Lilith up and where things are, each with a way there.
// Opened from the set-up guide on Today and from the menu.

import 'dart:async';

import 'package:lilith/data/health_repository.dart';
import 'package:lilith/domain/app_mode.dart';
import 'package:lilith/ui/components/components.dart';
import 'package:lilith/ui/core/data_route.dart';
import 'package:lilith/ui/profile/profile_screen.dart';
import 'package:lilith/ui/reminders/reminders_screen.dart';
import 'package:lilith/ui/settings/settings_screen.dart';
import 'package:lilith/ui/shell/shell_tabs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

abstract final class HelpKeys {
  static Key topic(HelpTopic t) => Key('help.${t.name}');
  static Key tab(ShellTab t) => Key('help.tab.${t.name}');
  static const Key menu = Key('help.menu');
}

/// Something to set up, each on a screen of its own.
enum HelpTopic { appLock, reminders, profile, sharing }

/// What there is to set up for someone who uses the app as [mode]: no
/// reminders or health profile for someone with no cycle of their own.
List<HelpTopic> helpTopicsFor(AppMode mode) => mode.tracksOwnCycle
    ? HelpTopic.values
    : const [HelpTopic.appLock, HelpTopic.sharing];

/// Opens Help over the tabs, with the health data handed on.
Future<void> openHelp(BuildContext context) =>
    pushWithData(context, const HelpScreen());

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final mode =
        context.watch<HealthRepository?>()?.data.modeInForce ?? AppMode.tracker;
    return PageScaffold(
      title: 'Help',
      children: [
        AppCard(
          icon: Icons.checklist_rounded,
          title: 'Set Lilith up',
          child: Column(
            children: [
              for (final topic in helpTopicsFor(mode))
                _Entry(
                  key: HelpKeys.topic(topic),
                  icon: _topicIcon(topic),
                  title: _topicTitle(topic),
                  text: _topicText(topic, mode),
                  onTap: () => _open(context, topic),
                ),
            ],
          ),
        ),
        AppCard(
          icon: Icons.explore_outlined,
          title: 'Where things are',
          child: Column(
            children: [
              for (final tab in shellTabsFor(mode))
                if (tab != ShellTab.today)
                  _Entry(
                    key: HelpKeys.tab(tab),
                    icon: tab.icon,
                    title: tab.label,
                    text: _tabText(tab),
                    onTap: () => _show(context, tab),
                  ),
              _Entry(
                key: HelpKeys.menu,
                icon: Icons.more_vert_rounded,
                title: 'The menu',
                text: mode.tracksOwnCycle
                    ? 'At the top right of every tab: your health profile, '
                          'settings, this help, and logging out.'
                    : 'At the top right of every tab: settings, this help, '
                          'and logging out.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Opens the screen [topic] is set up on, over Help, so back returns
  /// here; sharing and following live on a tab instead.
  static void _open(BuildContext context, HelpTopic topic) => switch (topic) {
    HelpTopic.appLock => unawaited(
      pushWithData(context, const SettingsScreen()),
    ),
    HelpTopic.reminders => unawaited(
      pushWithData(context, const RemindersScreen()),
    ),
    HelpTopic.profile => unawaited(
      pushWithData(context, const ProfileScreen()),
    ),
    HelpTopic.sharing => _show(context, ShellTab.pod),
  };

  /// Closes Help, and whatever it was opened over, to show [tab].
  static void _show(BuildContext context, ShellTab tab) {
    final tabs = context.read<ShellTabs>();
    Navigator.of(context).popUntil((route) => route.isFirst);
    tabs.show(tab);
  }

  static IconData _topicIcon(HelpTopic topic) => switch (topic) {
    HelpTopic.appLock => Icons.lock_outline_rounded,
    HelpTopic.reminders => Icons.alarm_rounded,
    HelpTopic.profile => Icons.favorite_border_rounded,
    HelpTopic.sharing => Icons.people_outline_rounded,
  };

  static String _topicTitle(HelpTopic topic) => switch (topic) {
    HelpTopic.appLock => 'Lock Lilith with a PIN',
    HelpTopic.reminders => 'Reminders',
    HelpTopic.profile => 'Your health profile',
    HelpTopic.sharing => 'Sharing and following',
  };

  static String _topicText(HelpTopic topic, AppMode mode) => switch (topic) {
    HelpTopic.appLock => 'So nobody else can open it. In Settings.',
    HelpTopic.reminders =>
      'For your period, a daily log, and pills, patches or rings.',
    HelpTopic.profile =>
      'Contraception, pregnancy and other things that change the '
          'predictions.',
    HelpTopic.sharing when mode.tracksOwnCycle =>
      'Share your cycle with someone you trust, or follow someone who '
          'shares with you. On the Pod tab.',
    HelpTopic.sharing => 'Follow someone who shares with you. On the Pod tab.',
  };

  static String _tabText(ShellTab tab) => switch (tab) {
    ShellTab.today => '',
    ShellTab.log =>
      'What you noticed each day: flow, symptoms, moods and more.',
    ShellTab.history =>
      'Past periods and temperatures, and your cycles in numbers.',
    ShellTab.relief => 'Ideas that may ease symptoms, and what helped you.',
    ShellTab.pod => 'Where your data lives: sharing, following and export.',
    ShellTab.learn => 'How the cycle works, and where the facts come from.',
  };
}

/// One line of Help: what it is, a sentence on it, and a tap to go there
/// when there is somewhere to go.
class _Entry extends StatelessWidget {
  const _Entry({
    required this.icon,
    required this.title,
    required this.text,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(text),
    trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded),
    onTap: onTap,
  );
}
