import '../models/app_settings.dart';
import '../models/reminder.dart';

/// A daily window during which reminders stay silent. May span midnight.
class QuietWindow {
  final QuietTime start;
  final QuietTime end;

  const QuietWindow(this.start, this.end);

  bool contains(DateTime time) {
    final t = time.hour * 60 + time.minute;
    final s = start.minutesOfDay;
    final e = end.minutesOfDay;
    if (s == e) return false;
    if (s < e) return t >= s && t < e;
    return t >= s || t < e;
  }

  /// The first time the window ends strictly after [time].
  DateTime nextEnd(DateTime time) {
    final today =
        DateTime(time.year, time.month, time.day, end.hour, end.minute);
    if (today.isAfter(time)) return today;
    return DateTime(
        time.year, time.month, time.day + 1, end.hour, end.minute);
  }

  /// [time] itself, or the end of the window if [time] falls inside it.
  DateTime push(DateTime time) => contains(time) ? nextEnd(time) : time;
}

/// All the timing rules of the app, with no I/O, so they can be unit tested
/// and shared by the in-app alarm, the dashboard and notification scheduling.
class ScheduleCalculator {
  ScheduleCalculator._();

  /// How many alerts are queued with the OS ahead of time for reminders that
  /// keep alerting. More means longer coverage while the app is not running.
  static const int maxQueuedAlerts = 6;

  /// The reminder's own quiet hours if both ends are set, otherwise the
  /// global ones if enabled.
  static QuietWindow? quietWindow(Reminder reminder, AppSettings? settings) {
    final ownStart = reminder.quietHoursStart;
    final ownEnd = reminder.quietHoursEnd;
    if (ownStart != null && ownEnd != null) {
      return ownStart == ownEnd ? null : QuietWindow(ownStart, ownEnd);
    }
    if (settings != null && settings.useGlobalQuietHours) {
      final start = settings.globalQuietHoursStart;
      final end = settings.globalQuietHoursEnd;
      if (start != null && end != null && start != end) {
        return QuietWindow(start, end);
      }
    }
    return null;
  }

  static bool isInQuietHours(
    Reminder reminder,
    DateTime time, {
    AppSettings? settings,
  }) =>
      quietWindow(reminder, settings)?.contains(time) ?? false;

  /// The first moment after the reminder's last day.
  static DateTime? _endLimit(Reminder reminder) {
    final end = reminder.endDate;
    if (end == null) return null;
    return DateTime(end.year, end.month, end.day + 1);
  }

  /// True once the reminder's end date has fully passed.
  static bool hasEnded(Reminder reminder, DateTime now) {
    final limit = _endLimit(reminder);
    return limit != null && !now.isBefore(limit);
  }

  /// When the reminder is due. A time at or before [now] means it is due now
  /// and waiting for the user. Null means it will not alert (paused or ended).
  static DateTime? dueTime(
    Reminder reminder,
    DateTime now, {
    AppSettings? settings,
  }) {
    if (!reminder.isActive) return null;

    var due = reminder.snoozedUntil ??
        (reminder.lastTriggered ?? reminder.startDate ?? now)
            .add(reminder.interval);

    final start = reminder.startDate;
    if (start != null && due.isBefore(start)) due = start;

    due = quietWindow(reminder, settings)?.push(due) ?? due;

    final limit = _endLimit(reminder);
    if (limit != null && !due.isBefore(limit)) return null;

    return due;
  }

  /// True when the reminder is due and should be alerting in the app.
  /// An alarm never starts during quiet hours; it waits for them to end.
  static bool isDueNow(
    Reminder reminder,
    DateTime now, {
    AppSettings? settings,
  }) {
    final due = dueTime(reminder, now, settings: settings);
    if (due == null || due.isAfter(now)) return false;
    return !isInQuietHours(reminder, now, settings: settings);
  }

  /// Future alert times to queue with the OS, earliest first.
  ///
  /// Every reminder gets its due time (if still ahead). Reminders that keep
  /// alerting also get one alert per interval after that, so an unanswered
  /// reminder keeps alerting even if the app never runs again.
  static List<DateTime> upcomingAlerts(
    Reminder reminder,
    DateTime now, {
    AppSettings? settings,
    int maxCount = maxQueuedAlerts,
  }) {
    final due = dueTime(reminder, now, settings: settings);
    if (due == null) return const [];

    final alerts = <DateTime>[];
    if (due.isAfter(now)) alerts.add(due);

    if (reminder.behavior != WaterReminderBehavior.continuous) return alerts;

    final window = quietWindow(reminder, settings);
    final limit = _endLimit(reminder);
    final interval = reminder.interval;

    var t = due;
    if (!t.isAfter(now)) {
      // Jump over intervals already in the past.
      final missed = now.difference(t).inSeconds ~/ reminder.intervalSeconds;
      t = t.add(interval * missed);
    }

    while (alerts.length < maxCount) {
      // Continue from the pushed time so a long quiet window costs one step.
      t = window?.push(t.add(interval)) ?? t.add(interval);
      if (limit != null && !t.isBefore(limit)) break;
      if (t.isAfter(now)) alerts.add(t);
    }
    return alerts;
  }
}
