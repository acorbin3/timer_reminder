import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../models/medication_log.dart';
import '../models/reminder.dart';
import 'database_service.dart';
import 'notification_service.dart';

class ReminderService {
  static final ReminderService instance = ReminderService._init();
  final _db = DatabaseService.instance;
  final _notifications = NotificationService.instance;

  ReminderService._init();

  Future<void> initializeBackgroundTasks() async {
    try {
      await Workmanager().initialize(callbackDispatcher);
      await Workmanager().registerPeriodicTask(
        'reminder-check',
        'checkReminders',
        frequency: const Duration(minutes: 15),
      );
    } catch (e) {
      // Not available on every platform (iOS needs extra set-up). Alerts are
      // queued ahead of time, so the app still works without it.
      debugPrint('[REMINDER SERVICE] Background task not registered: $e');
    }
  }

  /// Queues the alerts of one reminder with the OS.
  Future<void> _sync(Reminder reminder, {bool cancelExisting = true}) async {
    final type = await _db.getReminderType(reminder.reminderTypeId);
    final settings = await _db.getSettings();
    await _notifications.syncReminder(
      reminder,
      type,
      settings: settings,
      cancelExisting: cancelExisting,
    );
  }

  /// Re-queues one reminder's alerts, clearing any that already fired.
  Future<void> syncReminder(Reminder reminder) => _sync(reminder);

  /// Queues alerts for every active reminder.
  ///
  /// [cancelExisting] false only adds, so alerts that are on screen and
  /// unanswered are left alone. The background task uses that.
  Future<void> rescheduleAll({bool cancelExisting = true}) async {
    final reminders = await _db.getActiveReminders();
    for (final reminder in reminders) {
      await _sync(reminder, cancelExisting: cancelExisting);
    }
  }

  /// Applies a notification action. Safe to call from a background isolate.
  Future<void> applyEvent(NotificationEvent event) async {
    switch (event.action) {
      case ReminderAction.taken:
        await markReminderTaken(event.reminderId);
      case ReminderAction.skip:
        await skipReminder(event.reminderId);
      case ReminderAction.snooze:
        await snoozeReminder(event.reminderId, event.snoozeMinutes);
      case ReminderAction.open:
        break;
    }
  }

  /// Logs the reminder as taken and restarts (or pauses) its timer.
  /// Returns the log entry if one was written.
  Future<MedicationLog?> markReminderTaken(
    int reminderId, {
    String? notes,
    String? dosageAmount,
  }) async {
    final reminder = await _db.getReminder(reminderId);
    if (reminder == null) return null;
    final now = DateTime.now();

    MedicationLog? log;
    if (reminder.trackHistory) {
      log = await _db.createLog(
        MedicationLog(
          reminderId: reminderId,
          timestamp: now,
          action: LogAction.taken,
          notes: notes,
          dosageAmount: dosageAmount,
        ),
      );
    }

    final pause =
        reminder.behavior == WaterReminderBehavior.pauseUntilResumed;
    final updated = reminder.copyWith(
      isActive: pause ? false : null,
      lastTriggered: now,
      clearSnooze: true,
    );
    await _db.updateReminder(updated);
    await _sync(updated);
    return log;
  }

  Future<void> skipReminder(int reminderId) async {
    final reminder = await _db.getReminder(reminderId);
    if (reminder == null) return;
    final now = DateTime.now();

    if (reminder.trackHistory) {
      await _db.createLog(
        MedicationLog(
          reminderId: reminderId,
          timestamp: now,
          action: LogAction.skipped,
        ),
      );
    }

    final updated = reminder.copyWith(lastTriggered: now, clearSnooze: true);
    await _db.updateReminder(updated);
    await _sync(updated);
  }

  Future<void> snoozeReminder(int reminderId, int minutes) async {
    final reminder = await _db.getReminder(reminderId);
    if (reminder == null || minutes <= 0) return;
    final now = DateTime.now();

    if (reminder.trackHistory) {
      await _db.createLog(
        MedicationLog(
          reminderId: reminderId,
          timestamp: now,
          action: LogAction.snoozed,
          notes: 'Snoozed for $minutes minutes',
        ),
      );
    }

    final updated =
        reminder.copyWith(snoozedUntil: now.add(Duration(minutes: minutes)));
    await _db.updateReminder(updated);
    await _sync(updated);
  }

  /// Restarts the timer from now without logging anything.
  Future<void> restartTimer(int reminderId) async {
    final reminder = await _db.getReminder(reminderId);
    if (reminder == null) return;
    final updated =
        reminder.copyWith(lastTriggered: DateTime.now(), clearSnooze: true);
    await _db.updateReminder(updated);
    await _sync(updated);
  }

  Future<void> setActive(int reminderId, bool active) async {
    final reminder = await _db.getReminder(reminderId);
    if (reminder == null) return;
    final updated = reminder.copyWith(
      isActive: active,
      // Resuming starts a fresh interval rather than alerting straight away.
      lastTriggered: active ? DateTime.now() : null,
      clearSnooze: true,
    );
    await _db.updateReminder(updated);
    await _sync(updated);
  }

  /// Puts a reminder back as it was and removes [log]. Used by Undo.
  Future<void> restore(Reminder previous, MedicationLog? log) async {
    final logId = log?.id;
    if (logId != null) await _db.deleteLog(logId);
    await _db.updateReminder(previous);
    await _sync(previous);
  }

  Future<void> createReminder(Reminder reminder) async {
    final created = await _db.createReminder(reminder);
    await _sync(created);
  }

  Future<void> updateReminder(Reminder reminder) async {
    await _db.updateReminder(reminder);
    await _sync(reminder);
  }

  Future<void> deleteReminder(int reminderId) async {
    await _notifications.cancelReminder(reminderId);
    await _db.deleteReminder(reminderId);
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      if (task == 'checkReminders') {
        await ReminderService.instance.rescheduleAll(cancelExisting: false);
      }
      return true;
    } catch (e) {
      debugPrint('[WORKMANAGER] Task $task failed: $e');
      return false;
    }
  });
}
