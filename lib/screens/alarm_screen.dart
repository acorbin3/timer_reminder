import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/reminder_type.dart';
import '../providers/reminder_provider.dart';
import '../services/alarm_sound_service.dart';
import '../services/notification_service.dart';
import '../utils/formatters.dart';
import '../widgets/medication_option_chips.dart';

/// Full-screen alarm for one due reminder. It can only be left by answering
/// it (taken, snooze or skip), and closes itself if the reminder is answered
/// elsewhere, for example from the notification.
class AlarmScreen extends StatefulWidget {
  final int reminderId;

  /// When the reminder became due.
  final DateTime dueAt;

  const AlarmScreen({
    super.key,
    required this.reminderId,
    required this.dueAt,
  });

  static int _openCount = 0;

  /// Whether an alarm screen is currently on screen.
  static bool get isShowing => _openCount > 0;

  @override
  State<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends State<AlarmScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  Timer? _ticker;
  final Set<String> _selectedOptions = {};
  bool _busy = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    AlarmScreen._openCount++;
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);

    final reminder =
        context.read<ReminderProvider>().reminderById(widget.reminderId);
    AlarmSoundService.instance
        .playAlarm(customSoundPath: reminder?.notificationSound);

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    if (!mounted) return;
    if (!_busy) {
      // Answered from the notification, edited, paused or deleted meanwhile.
      final provider = context.read<ReminderProvider>();
      final reminder = provider.reminderById(widget.reminderId);
      final due = reminder == null ? null : provider.dueTimeFor(reminder);
      if (due == null || due.isAfter(DateTime.now())) {
        _close();
        return;
      }
    }
    setState(() {});
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    final route = ModalRoute.of(context);
    if (route != null) Navigator.of(context).removeRoute(route);
  }

  @override
  void dispose() {
    AlarmScreen._openCount--;
    _ticker?.cancel();
    _pulse.dispose();
    AlarmSoundService.instance.stopAlarm();
    NotificationService.instance.cancelActiveAlarm(widget.reminderId);
    super.dispose();
  }

  Future<void> _respond(Future<void> Function(ReminderProvider) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final provider = context.read<ReminderProvider>();
    final messenger = ScaffoldMessenger.of(context);
    AlarmSoundService.instance.stopAlarm();
    try {
      await action(provider);
      _close();
    } catch (e) {
      debugPrint('[ALARM SCREEN] Action failed: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text('That did not save. Please try again.')),
      );
      if (mounted) setState(() => _busy = false);
    }
  }

  void _markTaken() {
    final notes = _selectedOptions.join(', ');
    _respond((provider) => provider.markTaken(
          widget.reminderId,
          notes: notes.isEmpty ? null : notes,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReminderProvider>();
    final reminder = provider.reminderById(widget.reminderId);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final category = reminder == null
        ? ReminderCategory.custom
        : provider.categoryOf(reminder);
    final isMedication = category == ReminderCategory.medication;
    final options = reminder?.medicationOptionList ?? const <String>[];
    final lastTaken = provider.lastTakenLog(widget.reminderId);
    final waiting = DateTime.now().difference(widget.dueAt);
    final description = reminder?.description;

    return PopScope(
      // An alarm has to be answered; Snooze and Skip are the ways out.
      canPop: false,
      child: Scaffold(
        backgroundColor: scheme.primaryContainer,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
                  child: Column(
                    children: [
                      ScaleTransition(
                        scale: Tween<double>(begin: 0.85, end: 1.0).animate(
                          CurvedAnimation(
                            parent: _pulse,
                            curve: Curves.easeInOut,
                          ),
                        ),
                        child: Icon(
                          switch (category) {
                            ReminderCategory.medication => Icons.medication,
                            ReminderCategory.water => Icons.water_drop,
                            ReminderCategory.custom => Icons.alarm,
                          },
                          size: 88,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        reminder?.title ?? 'Reminder',
                        style: textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: scheme.onPrimaryContainer,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (description != null && description.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          description,
                          style: textTheme.bodyLarge
                              ?.copyWith(color: scheme.onPrimaryContainer),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      const SizedBox(height: 16),
                      Chip(
                        avatar: Icon(Icons.schedule,
                            size: 18, color: scheme.onErrorContainer),
                        label: Text(
                          waiting.inSeconds < 60
                              ? 'Due now'
                              : 'Due ${formatElapsed(waiting)}',
                        ),
                        labelStyle: textTheme.labelLarge
                            ?.copyWith(color: scheme.onErrorContainer),
                        backgroundColor: scheme.errorContainer,
                        side: BorderSide.none,
                      ),
                      if (reminder != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Every ${formatInterval(reminder.intervalSeconds)}'
                          '${lastTaken == null ? '' : ' · last taken ${formatDayAndTime(lastTaken.timestamp, DateTime.now())}'}',
                          style: textTheme.bodyMedium
                              ?.copyWith(color: scheme.onPrimaryContainer),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (options.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        Card(
                          elevation: 0,
                          color: scheme.surface,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            child: MedicationOptionChips(
                              options: options,
                              selected: _selectedOptions,
                              lastTaken: lastTaken?.notes,
                              onChanged: () => setState(() {}),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 64,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _markTaken,
                        icon: const Icon(Icons.check_circle, size: 28),
                        label: Text(
                          isMedication ? 'Mark as Taken' : 'Done',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Snooze for',
                        style: textTheme.labelLarge
                            ?.copyWith(color: scheme.onPrimaryContainer),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final minutes in const [5, 10, 15]) ...[
                          if (minutes != 5) const SizedBox(width: 12),
                          Expanded(
                            child: SizedBox(
                              height: 52,
                              child: FilledButton.tonal(
                                onPressed: _busy
                                    ? null
                                    : () => _respond((provider) =>
                                        provider.snoozeReminder(
                                            widget.reminderId, minutes)),
                                child: Text(
                                  '$minutes min',
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () => _respond((provider) =>
                                provider.skipReminder(widget.reminderId)),
                        child: const Text(
                          'Skip this one',
                          style: TextStyle(fontSize: 16),
                        ),
                      ),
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
