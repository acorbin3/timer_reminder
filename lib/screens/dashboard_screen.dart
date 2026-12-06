import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/medication_log.dart';
import '../models/reminder.dart';
import '../models/reminder_type.dart';
import '../providers/reminder_provider.dart';
import '../utils/formatters.dart';
import '../widgets/log_action.dart';
import '../widgets/medication_option_chips.dart';
import 'history_screen.dart';
import 'reminder_form_screen.dart';
import 'settings_screen.dart';

enum _CardAction { snooze, skip, restart, pause, edit }

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Keeps the countdowns moving.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _openForm([Reminder? reminder]) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ReminderFormScreen(reminder: reminder),
      ),
    );
  }

  Future<void> _markTaken(Reminder reminder) async {
    final provider = context.read<ReminderProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final isMedication =
        provider.categoryOf(reminder) == ReminderCategory.medication;

    String? notes;
    final options = reminder.medicationOptionList;
    if (options.isNotEmpty) {
      notes = await pickMedicationOptions(
        context,
        title: reminder.title,
        options: options,
        lastTaken: provider.lastTakenLog(reminder.id!)?.notes,
      );
      if (notes == null) return; // Sheet dismissed.
    }

    final log = await provider.markTaken(
      reminder.id!,
      notes: (notes == null || notes.isEmpty) ? null : notes,
    );
    final next = provider.reminderById(reminder.id!);
    final nextDue = next == null ? null : provider.dueTimeFor(next);

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${reminder.title} ${isMedication ? 'marked as taken' : 'done'}'
            '${nextDue == null ? '' : ' · next at ${formatDayAndTime(nextDue, DateTime.now())}'}',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => provider.restore(reminder, log),
          ),
        ),
      );
  }

  Future<void> _snooze(Reminder reminder) async {
    final provider = context.read<ReminderProvider>();
    final minutes = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final minutes in const [5, 10, 15, 30])
              ListTile(
                leading: const Icon(Icons.snooze),
                title: Text('Snooze $minutes minutes'),
                onTap: () => Navigator.pop(context, minutes),
              ),
          ],
        ),
      ),
    );
    if (minutes != null) await provider.snoozeReminder(reminder.id!, minutes);
  }

  Future<void> _onCardAction(Reminder reminder, _CardAction action) async {
    final provider = context.read<ReminderProvider>();
    final messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case _CardAction.snooze:
        await _snooze(reminder);
      case _CardAction.skip:
        await provider.skipReminder(reminder.id!);
      case _CardAction.restart:
        await provider.restartTimer(reminder.id!);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('${reminder.title} timer restarted'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => provider.restore(reminder, null),
              ),
            ),
          );
      case _CardAction.pause:
        await provider.setActive(reminder.id!, false);
      case _CardAction.edit:
        _openForm(reminder);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReminderProvider>();
    final now = DateTime.now();

    Widget body;
    if (!provider.hasLoaded) {
      body = const Center(child: CircularProgressIndicator());
    } else if (provider.reminders.isEmpty) {
      body = _EmptyState(
        error: provider.loadError,
        onCreate: _openForm,
      );
    } else {
      final active = provider.activeReminders;
      // Due first (longest waiting on top), then by what comes next.
      final far = DateTime(9999);
      active.sort((a, b) => (provider.dueTimeFor(a, now) ?? far)
          .compareTo(provider.dueTimeFor(b, now) ?? far));
      final paused = provider.inactiveReminders;

      body = RefreshIndicator(
        onRefresh: () async {
          await provider.loadData();
          await provider.rescheduleAllReminders(cancelExisting: false);
          await provider.refreshNotificationStatus();
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            if (!provider.notificationsEnabled)
              _NotificationsOffBanner(
                onEnable: provider.requestNotificationPermission,
              ),
            if (active.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('All reminders are paused')),
              ),
            for (final reminder in active)
              _ReminderCard(
                reminder: reminder,
                now: now,
                onTaken: () => _markTaken(reminder),
                onAction: (action) => _onCardAction(reminder, action),
                onTap: () => _openForm(reminder),
              ),
            if (paused.isNotEmpty) ...[
              const _SectionHeader('Paused'),
              for (final reminder in paused)
                Card(
                  elevation: 0,
                  color:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const Icon(Icons.pause_circle_outline),
                    title: Text(reminder.title),
                    subtitle: Text(
                        'Every ${formatInterval(reminder.intervalSeconds)}'),
                    trailing: FilledButton.tonal(
                      onPressed: () => provider.setActive(reminder.id!, true),
                      child: const Text('Resume'),
                    ),
                    onTap: () => _openForm(reminder),
                  ),
                ),
            ],
            const _SectionHeader('Today'),
            _TodayActivity(logs: provider.todayLogs),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Timer Reminder'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'History',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const HistoryScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: body,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openForm,
        icon: const Icon(Icons.add),
        label: const Text('New reminder'),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String? error;
  final VoidCallback onCreate;
  const _EmptyState({required this.onCreate, this.error});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.alarm_add, size: 72, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              error ?? 'No reminders yet',
              style: textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Add a reminder for a medication or for drinking water, and '
              'it will alert you every few hours until you turn it off.',
              style: textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add),
              label: const Text('Add your first reminder'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationsOffBanner extends StatelessWidget {
  final VoidCallback onEnable;
  const _NotificationsOffBanner({required this.onEnable});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.errorContainer,
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading:
            Icon(Icons.notifications_off, color: scheme.onErrorContainer),
        title: Text(
          'Notifications are off',
          style: TextStyle(
            color: scheme.onErrorContainer,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          'Reminders can only alert you while this app is open.',
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        trailing: TextButton(onPressed: onEnable, child: const Text('Turn on')),
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  final Reminder reminder;
  final DateTime now;
  final VoidCallback onTaken;
  final ValueChanged<_CardAction> onAction;
  final VoidCallback onTap;

  const _ReminderCard({
    required this.reminder,
    required this.now,
    required this.onTaken,
    required this.onAction,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReminderProvider>();
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final category = provider.categoryOf(reminder);
    final isMedication = category == ReminderCategory.medication;
    final due = provider.dueTimeFor(reminder, now);
    final isDue = due != null && !due.isAfter(now);
    final isSnoozed = !isDue && reminder.snoozedUntil != null;
    final inQuietHours =
        isDue && (provider.quietWindowFor(reminder)?.contains(now) ?? false);
    final lastTaken = provider.lastTakenLog(reminder.id!);

    // Status line: what happens next, in one glance.
    final IconData statusIcon;
    final String statusLabel;
    final String statusValue;
    Color statusBackground = scheme.secondaryContainer;
    Color statusForeground = scheme.onSecondaryContainer;
    if (due == null) {
      statusIcon = Icons.event_busy;
      statusLabel = 'Ended';
      statusValue = 'End date has passed';
      statusBackground = scheme.surfaceContainerHighest;
      statusForeground = scheme.onSurfaceVariant;
    } else if (isDue) {
      statusIcon = inQuietHours ? Icons.bedtime : Icons.notifications_active;
      statusLabel = inQuietHours ? 'Due · quiet hours' : 'Due now';
      final waiting = now.difference(due);
      statusValue =
          waiting.inSeconds < 60 ? 'Just now' : formatElapsed(waiting);
      statusBackground = scheme.errorContainer;
      statusForeground = scheme.onErrorContainer;
    } else {
      statusIcon = isSnoozed ? Icons.snooze : Icons.timer_outlined;
      statusLabel = isSnoozed
          ? 'Snoozed until ${formatDayAndTime(due, now)}'
          : 'Next at ${formatDayAndTime(due, now)}';
      statusValue = formatCountdown(due.difference(now));
      if (isSnoozed) {
        statusBackground = scheme.tertiaryContainer;
        statusForeground = scheme.onTertiaryContainer;
      }
    }

    final details = [
      'Every ${formatInterval(reminder.intervalSeconds)}',
      if (lastTaken != null)
        'last ${formatDayAndTime(lastTaken.timestamp, now)}'
            '${(lastTaken.notes ?? '').isEmpty ? '' : ' (${lastTaken.notes})'}',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Icon(
                      switch (category) {
                        ReminderCategory.medication => Icons.medication,
                        ReminderCategory.water => Icons.water_drop,
                        ReminderCategory.custom => Icons.alarm,
                      },
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(reminder.title, style: textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          details,
                          style: textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<_CardAction>(
                    tooltip: 'More',
                    onSelected: onAction,
                    itemBuilder: (context) => [
                      if (isDue) ...const [
                        PopupMenuItem(
                          value: _CardAction.snooze,
                          child: ListTile(
                            leading: Icon(Icons.snooze),
                            title: Text('Snooze'),
                          ),
                        ),
                        PopupMenuItem(
                          value: _CardAction.skip,
                          child: ListTile(
                            leading: Icon(Icons.skip_next),
                            title: Text('Skip this one'),
                          ),
                        ),
                      ],
                      const PopupMenuItem(
                        value: _CardAction.restart,
                        child: ListTile(
                          leading: Icon(Icons.restart_alt),
                          title: Text('Restart timer'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: _CardAction.pause,
                        child: ListTile(
                          leading: Icon(Icons.pause),
                          title: Text('Pause'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: _CardAction.edit,
                        child: ListTile(
                          leading: Icon(Icons.edit),
                          title: Text('Edit'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: statusBackground,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(statusIcon, size: 18, color: statusForeground),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    statusLabel,
                                    style: textTheme.labelSmall
                                        ?.copyWith(color: statusForeground),
                                  ),
                                  Text(
                                    statusValue,
                                    style: textTheme.titleSmall?.copyWith(
                                      color: statusForeground,
                                      fontWeight: FontWeight.bold,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (due != null)
                      isDue
                          ? FilledButton.icon(
                              onPressed: onTaken,
                              icon: const Icon(Icons.check),
                              label: Text(isMedication ? 'Taken' : 'Done'),
                            )
                          : FilledButton.tonalIcon(
                              onPressed: onTaken,
                              icon: const Icon(Icons.check),
                              label: Text(isMedication ? 'Taken' : 'Done'),
                            ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodayActivity extends StatelessWidget {
  final List<MedicationLog> logs;
  const _TodayActivity({required this.logs});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReminderProvider>();
    final scheme = Theme.of(context).colorScheme;

    if (logs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Nothing logged yet today.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    }

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      child: Column(
        children: [
          for (final log in logs)
            ListTile(
              dense: true,
              leading: LogActionIcon(log.action),
              title: Text(
                  provider.reminderById(log.reminderId)?.title ?? 'Reminder'),
              subtitle: Text([
                logActionLabel(log.action),
                if ((log.notes ?? '').isNotEmpty)
                  log.notes!.replaceFirst('Snoozed for ', ''),
                if ((log.dosageAmount ?? '').isNotEmpty) log.dosageAmount!,
              ].join(' · ')),
              trailing: Text(formatTime(log.timestamp)),
            ),
        ],
      ),
    );
  }
}
