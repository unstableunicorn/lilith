// The line above the tabs while the phone and the pod are not in step.

import 'package:lilith/data/health_repository.dart';
import 'package:lilith/data/session_repository.dart';
import 'package:lilith/ui/components/components.dart';
import 'package:lilith/ui/core/sync_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

abstract final class SyncNoticeKeys {
  static const Key message = Key('syncNotice.message');
  static const Key action = Key('syncNotice.action');
}

class SyncNotice extends StatefulWidget {
  const SyncNotice({super.key});

  @override
  State<SyncNotice> createState() => _SyncNoticeState();
}

class _SyncNoticeState extends State<SyncNotice> {
  bool _working = false;

  Future<void> _act(SyncAction action) async {
    final health = context.read<HealthRepository>();
    final session = context.read<SessionRepository>();
    setState(() => _working = true);
    try {
      if (action == SyncAction.signIn) {
        await session.login(session.provider, context);
      }
      await health.sync();
    } on Object {
      // A sign-in not finished, or still no network: the line stays and
      // says what is owed.
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final health = context.watch<HealthRepository>();
    final notice = syncNoticeFor(
      unsent: health.hasUnsent,
      blockedBy: health.blockedBy,
      sending: health.isSending,
    );
    if (notice == null) return const SizedBox.shrink();
    final action = notice.action;
    return StatusStrip(
      message: notice.message,
      messageKey: SyncNoticeKeys.message,
      actionKey: SyncNoticeKeys.action,
      actionLabel: action?.label,
      onAction: action == null || _working ? null : () => _act(action),
    );
  }
}
