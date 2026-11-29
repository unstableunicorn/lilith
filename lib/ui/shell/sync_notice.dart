// The line above the tabs while the phone and the pod are not in step.

import 'package:material_ui/material_ui.dart';

abstract final class SyncNoticeKeys {
  static const Key message = Key('syncNotice.message');
  static const Key action = Key('syncNotice.action');
}

class SyncNotice extends StatelessWidget {
  const SyncNotice({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
