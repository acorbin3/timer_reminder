import 'package:flutter/material.dart';

import '../models/medication_log.dart';

String logActionLabel(LogAction action) => switch (action) {
      LogAction.taken => 'Taken',
      LogAction.skipped => 'Skipped',
      LogAction.snoozed => 'Snoozed',
    };

class LogActionIcon extends StatelessWidget {
  final LogAction action;
  const LogActionIcon(this.action, {super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (action) {
      LogAction.taken => const Icon(Icons.check_circle, color: Colors.green),
      LogAction.skipped => Icon(Icons.cancel, color: scheme.error),
      LogAction.snoozed => Icon(Icons.snooze, color: scheme.tertiary),
    };
  }
}
