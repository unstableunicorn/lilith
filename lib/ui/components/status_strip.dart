// A quiet line of standing information with at most one thing to tap,
// such as "saved on this phone, not on your pod yet". Not an error: for
// those there is NoticeBanner.

import 'package:lilith/ui/theme/lilith_theme.dart';
import 'package:material_ui/material_ui.dart';

class StatusStrip extends StatelessWidget {
  const StatusStrip({
    required this.message,
    this.actionLabel,
    this.onAction,
    this.messageKey,
    this.actionKey,
    super.key,
  });

  final String message;

  /// The button's words; no button without them.
  final String? actionLabel;

  /// Null disables the button, as while its work is under way.
  final VoidCallback? onAction;
  final Key? messageKey;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.lg,
          Space.xs,
          Space.sm,
          Space.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                key: messageKey,
                message,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSecondaryContainer),
              ),
            ),
            if (actionLabel case final label?)
              TextButton(
                key: actionKey,
                onPressed: onAction,
                child: Text(label),
              ),
          ],
        ),
      ),
    );
  }
}
