import 'package:flutter_test/flutter_test.dart';
import 'package:timer_reminder/models/app_settings.dart';
import 'package:timer_reminder/models/reminder.dart';
import 'package:timer_reminder/services/schedule_calculator.dart';

Reminder _reminder({
  int intervalSeconds = 3600,
  DateTime? lastTriggered,
  DateTime? snoozedUntil,
  DateTime? endDate,
  QuietTime? quietStart,
  QuietTime? quietEnd,
  bool isActive = true,
  WaterReminderBehavior behavior = WaterReminderBehavior.continuous,
}) =>
    Reminder(
      id: 1,
      reminderTypeId: 1,
      title: 'Pain medication',
      intervalSeconds: intervalSeconds,
      lastTriggered: lastTriggered,
      snoozedUntil: snoozedUntil,
      endDate: endDate,
      quietHoursStart: quietStart,
      quietHoursEnd: quietEnd,
      isActive: isActive,
      waterBehavior: behavior,
    );

const _tenPm = QuietTime(hour: 22, minute: 0);
const _sixAm = QuietTime(hour: 6, minute: 0);

void main() {
  group('QuietWindow', () {
    const overnight = QuietWindow(_tenPm, _sixAm);

    test('overnight window spans midnight', () {
      expect(overnight.contains(DateTime(2026, 1, 1, 23)), isTrue);
      expect(overnight.contains(DateTime(2026, 1, 1, 5, 59)), isTrue);
      expect(overnight.contains(DateTime(2026, 1, 1, 6)), isFalse);
      expect(overnight.contains(DateTime(2026, 1, 1, 21, 59)), isFalse);
    });

    test('a time before midnight is pushed to the next morning', () {
      // The old code returned 6:00 on the same day, which is in the past
      // and made scheduling throw.
      expect(
        overnight.push(DateTime(2026, 1, 1, 23)),
        DateTime(2026, 1, 2, 6),
      );
    });

    test('a time after midnight is pushed to the same morning', () {
      expect(overnight.push(DateTime(2026, 1, 2, 3)), DateTime(2026, 1, 2, 6));
    });

    test('a time outside the window is left alone', () {
      final noon = DateTime(2026, 1, 1, 12);
      expect(overnight.push(noon), noon);
    });

    test('identical start and end never match', () {
      const empty = QuietWindow(_tenPm, _tenPm);
      expect(empty.contains(DateTime(2026, 1, 1, 22)), isFalse);
    });
  });

  group('dueTime', () {
    final noon = DateTime(2026, 1, 1, 12);

    test('is one interval after the timer last restarted', () {
      final reminder = _reminder(lastTriggered: noon);
      expect(
        ScheduleCalculator.dueTime(reminder, noon),
        DateTime(2026, 1, 1, 13),
      );
    });

    test('stays in the past while unanswered, however late', () {
      // The old code only showed an alarm within 30 seconds of its time, so
      // a reminder missed while the app was closed never alerted again.
      final reminder = _reminder(lastTriggered: noon);
      final muchLater = DateTime(2026, 1, 3, 9);
      expect(
        ScheduleCalculator.dueTime(reminder, muchLater),
        DateTime(2026, 1, 1, 13),
      );
      expect(ScheduleCalculator.isDueNow(reminder, muchLater), isTrue);
    });

    test('is not due before its time', () {
      final reminder = _reminder(lastTriggered: noon);
      expect(
        ScheduleCalculator.isDueNow(reminder, DateTime(2026, 1, 1, 12, 59, 59)),
        isFalse,
      );
      expect(
        ScheduleCalculator.isDueNow(reminder, DateTime(2026, 1, 1, 13)),
        isTrue,
      );
    });

    test('snooze replaces the due time', () {
      final reminder = _reminder(
        lastTriggered: noon,
        snoozedUntil: DateTime(2026, 1, 1, 13, 10),
      );
      expect(
        ScheduleCalculator.dueTime(reminder, DateTime(2026, 1, 1, 13, 1)),
        DateTime(2026, 1, 1, 13, 10),
      );
    });

    test('paused reminders are never due', () {
      final reminder = _reminder(lastTriggered: noon, isActive: false);
      expect(ScheduleCalculator.dueTime(reminder, noon), isNull);
    });

    test('a due time inside quiet hours waits for them to end', () {
      final reminder = _reminder(
        lastTriggered: DateTime(2026, 1, 1, 21, 30),
        quietStart: _tenPm,
        quietEnd: _sixAm,
      );
      expect(
        ScheduleCalculator.dueTime(reminder, DateTime(2026, 1, 1, 21, 45)),
        DateTime(2026, 1, 2, 6),
      );
    });

    test('an alarm does not start during quiet hours', () {
      final reminder = _reminder(
        lastTriggered: DateTime(2026, 1, 1, 20),
        quietStart: _tenPm,
        quietEnd: _sixAm,
      );
      // Due at 21:00, still unanswered at 23:00.
      expect(
        ScheduleCalculator.isDueNow(reminder, DateTime(2026, 1, 1, 23)),
        isFalse,
      );
      expect(
        ScheduleCalculator.isDueNow(reminder, DateTime(2026, 1, 2, 6)),
        isTrue,
      );
    });

    test('global quiet hours apply when the reminder has none', () {
      final reminder = _reminder(lastTriggered: DateTime(2026, 1, 1, 21, 30));
      const settings = AppSettings(
        useGlobalQuietHours: true,
        globalQuietHoursStart: _tenPm,
        globalQuietHoursEnd: _sixAm,
      );
      final now = DateTime(2026, 1, 1, 21, 45);
      expect(
        ScheduleCalculator.dueTime(reminder, now, settings: settings),
        DateTime(2026, 1, 2, 6),
      );
      expect(
        ScheduleCalculator.dueTime(reminder, now),
        DateTime(2026, 1, 1, 22, 30),
      );
    });

    test('global quiet hours are ignored when switched off', () {
      final reminder = _reminder(lastTriggered: DateTime(2026, 1, 1, 21, 30));
      const settings = AppSettings(
        useGlobalQuietHours: false,
        globalQuietHoursStart: _tenPm,
        globalQuietHoursEnd: _sixAm,
      );
      expect(
        ScheduleCalculator.dueTime(
          reminder,
          DateTime(2026, 1, 1, 21, 45),
          settings: settings,
        ),
        DateTime(2026, 1, 1, 22, 30),
      );
    });

    test('the reminder\'s own quiet hours win over the global ones', () {
      final reminder = _reminder(
        lastTriggered: DateTime(2026, 1, 1, 12),
        quietStart: const QuietTime(hour: 13, minute: 0),
        quietEnd: const QuietTime(hour: 14, minute: 0),
      );
      const settings = AppSettings(
        useGlobalQuietHours: true,
        globalQuietHoursStart: _tenPm,
        globalQuietHoursEnd: _sixAm,
      );
      expect(
        ScheduleCalculator.dueTime(reminder, noon, settings: settings),
        DateTime(2026, 1, 1, 14),
      );
    });

    test('the end date is inclusive', () {
      // The date picker returns midnight at the start of the chosen day.
      final reminder = _reminder(
        lastTriggered: DateTime(2026, 1, 5, 20),
        endDate: DateTime(2026, 1, 5),
      );
      expect(
        ScheduleCalculator.dueTime(reminder, DateTime(2026, 1, 5, 20, 30)),
        DateTime(2026, 1, 5, 21),
      );
    });

    test('nothing is due after the end date', () {
      final reminder = _reminder(
        lastTriggered: DateTime(2026, 1, 5, 23, 30),
        endDate: DateTime(2026, 1, 5),
      );
      expect(
        ScheduleCalculator.dueTime(reminder, DateTime(2026, 1, 5, 23, 45)),
        isNull,
      );
    });
  });

  group('upcomingAlerts', () {
    final noon = DateTime(2026, 1, 1, 12);

    test('"keep reminding" queues one alert per interval', () {
      final reminder = _reminder(lastTriggered: noon);
      final alerts = ScheduleCalculator.upcomingAlerts(reminder, noon);
      expect(alerts, [
        for (var hour = 13; hour <= 18; hour++) DateTime(2026, 1, 1, hour),
      ]);
    });

    test('"remind once" queues a single alert', () {
      final reminder = _reminder(
        lastTriggered: noon,
        behavior: WaterReminderBehavior.resetOnCheck,
      );
      expect(
        ScheduleCalculator.upcomingAlerts(reminder, noon),
        [DateTime(2026, 1, 1, 13)],
      );
    });

    test('"remind once" queues nothing more once it has alerted', () {
      final reminder = _reminder(
        lastTriggered: noon,
        behavior: WaterReminderBehavior.resetOnCheck,
      );
      expect(
        ScheduleCalculator.upcomingAlerts(reminder, DateTime(2026, 1, 1, 15)),
        isEmpty,
      );
    });

    test('an overdue "keep reminding" reminder continues on its grid', () {
      final reminder = _reminder(lastTriggered: noon);
      final alerts = ScheduleCalculator.upcomingAlerts(
        reminder,
        DateTime(2026, 1, 1, 15, 20),
      );
      expect(alerts.first, DateTime(2026, 1, 1, 16));
      expect(alerts.length, ScheduleCalculator.maxQueuedAlerts);
    });

    test('alerts are all in the future and strictly increasing', () {
      final reminder = _reminder(
        intervalSeconds: 45 * 60,
        lastTriggered: DateTime(2026, 1, 1, 19),
        quietStart: _tenPm,
        quietEnd: _sixAm,
      );
      final now = DateTime(2026, 1, 1, 20, 10);
      final alerts = ScheduleCalculator.upcomingAlerts(reminder, now);
      expect(alerts, isNotEmpty);
      for (var i = 0; i < alerts.length; i++) {
        expect(alerts[i].isAfter(now), isTrue);
        if (i > 0) expect(alerts[i].isAfter(alerts[i - 1]), isTrue);
        expect(const QuietWindow(_tenPm, _sixAm).contains(alerts[i]), isFalse);
      }
    });

    test('repeats skip the night and resume in the morning', () {
      final reminder = _reminder(
        lastTriggered: DateTime(2026, 1, 1, 20),
        quietStart: _tenPm,
        quietEnd: _sixAm,
      );
      final alerts = ScheduleCalculator.upcomingAlerts(
        reminder,
        DateTime(2026, 1, 1, 20, 30),
        maxCount: 3,
      );
      expect(alerts, [
        DateTime(2026, 1, 1, 21),
        DateTime(2026, 1, 2, 6),
        DateTime(2026, 1, 2, 7),
      ]);
    });

    test('no alerts are queued past the end date', () {
      final reminder = _reminder(
        lastTriggered: DateTime(2026, 1, 5, 21),
        endDate: DateTime(2026, 1, 5),
      );
      expect(
        ScheduleCalculator.upcomingAlerts(reminder, DateTime(2026, 1, 5, 21)),
        [DateTime(2026, 1, 5, 22), DateTime(2026, 1, 5, 23)],
      );
    });

    test('paused reminders queue nothing', () {
      final reminder = _reminder(lastTriggered: noon, isActive: false);
      expect(ScheduleCalculator.upcomingAlerts(reminder, noon), isEmpty);
    });

    test('a very short interval far overdue does not loop for long', () {
      final reminder = _reminder(
        intervalSeconds: 10,
        lastTriggered: DateTime(2020),
      );
      final alerts = ScheduleCalculator.upcomingAlerts(reminder, noon);
      expect(alerts.length, ScheduleCalculator.maxQueuedAlerts);
      expect(alerts.first.difference(noon).inSeconds, lessThanOrEqualTo(10));
    });
  });
}
