import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:timer_reminder/models/reminder.dart';
import 'package:timer_reminder/providers/reminder_provider.dart';
import 'package:timer_reminder/screens/reminder_form_screen.dart';
import 'package:timer_reminder/services/notification_service.dart';
import 'package:timer_reminder/utils/formatters.dart';

void main() {
  group('Reminder', () {
    test('survives a round trip through the database map', () {
      final reminder = Reminder(
        id: 7,
        reminderTypeId: 2,
        title: 'Antibiotic',
        description: 'With food',
        intervalSeconds: 8 * 3600,
        lastTriggered: DateTime(2026, 1, 1, 8),
        snoozedUntil: DateTime(2026, 1, 1, 16, 10),
        endDate: DateTime(2026, 1, 10),
        quietHoursStart: const QuietTime(hour: 22, minute: 5),
        quietHoursEnd: const QuietTime(hour: 6, minute: 0),
        waterBehavior: WaterReminderBehavior.resetOnCheck,
        trackHistory: false,
        medicationOptions: 'Tylenol, Ibuprofen',
      );
      final copy = Reminder.fromMap(reminder.toMap());
      expect(copy.toMap(), reminder.toMap());
      expect(copy.quietHoursStart, const QuietTime(hour: 22, minute: 5));
      expect(copy.medicationOptionList, ['Tylenol', 'Ibuprofen']);
    });

    test('reads rows written before snooze and seconds existed', () {
      final reminder = Reminder.fromMap({
        'id': 1,
        'reminderTypeId': 1,
        'title': 'Water',
        'intervalMinutes': 30,
        'isActive': 1,
      });
      expect(reminder.intervalSeconds, 1800);
      expect(reminder.snoozedUntil, isNull);
      expect(reminder.trackHistory, isTrue);
    });

    test('malformed quiet hours are ignored instead of crashing', () {
      final reminder = Reminder.fromMap({
        'id': 1,
        'reminderTypeId': 1,
        'title': 'Water',
        'intervalSeconds': 60,
        'isActive': 1,
        'quietHoursStart': 'oops',
        'quietHoursEnd': '25:00',
      });
      expect(reminder.quietHoursStart, isNull);
      expect(reminder.quietHoursEnd, isNull);
    });

    test('copyWith can clear a snooze', () {
      final snoozed = Reminder(
        reminderTypeId: 1,
        title: 'Water',
        intervalSeconds: 60,
        snoozedUntil: DateTime(2026),
      );
      expect(snoozed.copyWith().snoozedUntil, DateTime(2026));
      expect(snoozed.copyWith(clearSnooze: true).snoozedUntil, isNull);
    });
  });

  group('NotificationEvent', () {
    test('reads the JSON payload', () {
      expect(NotificationEvent.parseReminderId('{"r":12,"t":1700000000000}'), 12);
    });

    test('reads the old pipe-separated payload', () {
      expect(NotificationEvent.parseReminderId('12|3|Title|Desc|1700'), 12);
    });

    test('a title containing a pipe no longer matters', () {
      expect(NotificationEvent.parseReminderId('{"r":4,"t":1}'), 4);
    });

    test('rejects rubbish', () {
      expect(NotificationEvent.parseReminderId(null), isNull);
      expect(NotificationEvent.parseReminderId(''), isNull);
      expect(NotificationEvent.parseReminderId('hello'), isNull);
    });

    test('maps action ids', () {
      expect(NotificationEvent.fromAction(1, 'mark_taken').action,
          ReminderAction.taken);
      expect(NotificationEvent.fromAction(1, 'skip').action, ReminderAction.skip);
      final snooze = NotificationEvent.fromAction(1, 'snooze_10');
      expect(snooze.action, ReminderAction.snooze);
      expect(snooze.snoozeMinutes, 10);
      expect(NotificationEvent.fromAction(1, null).action, ReminderAction.open);
      expect(NotificationEvent.fromAction(1, 'snooze_x').action,
          ReminderAction.open);
    });
  });

  group('formatters', () {
    test('formatInterval', () {
      expect(formatInterval(45), '45 seconds');
      expect(formatInterval(60), '1 minute');
      expect(formatInterval(1800), '30 minutes');
      expect(formatInterval(3600), '1 hour');
      expect(formatInterval(5400), '1.5 hours');
      expect(formatInterval(172800), '2 days');
    });

    test('formatCountdown', () {
      expect(formatCountdown(const Duration(seconds: 9)), '9s');
      expect(formatCountdown(const Duration(minutes: 4, seconds: 5)), '4m 05s');
      expect(formatCountdown(const Duration(hours: 1, minutes: 20)), '1h 20m');
      expect(formatCountdown(const Duration(days: 2, hours: 3)), '2d 3h');
      expect(formatCountdown(const Duration(seconds: -5)), '0s');
    });

    test('formatDayAndTime names nearby days', () {
      final now = DateTime(2026, 1, 1, 21);
      expect(formatDayAndTime(DateTime(2026, 1, 1, 22), now),
          isNot(contains('Tomorrow')));
      expect(formatDayAndTime(DateTime(2026, 1, 2, 6), now),
          startsWith('Tomorrow'));
    });
  });

  group('ReminderFormScreen', () {
    test('splitInterval picks the largest whole unit', () {
      expect(ReminderFormScreen.splitInterval(14400), (4, IntervalUnit.hours));
      expect(ReminderFormScreen.splitInterval(5400), (90, IntervalUnit.minutes));
      expect(ReminderFormScreen.splitInterval(90), (90, IntervalUnit.seconds));
      expect(ReminderFormScreen.splitInterval(172800), (2, IntervalUnit.days));
      // The old form capped the value at 600, silently changing 1000 minutes.
      expect(
          ReminderFormScreen.splitInterval(61000 * 60), (61000, IntervalUnit.minutes));
    });

    testWidgets('a new reminder needs a name and a valid interval',
        (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ReminderProvider(),
          child: const MaterialApp(home: ReminderFormScreen()),
        ),
      );

      // No "create default types" gate any more: the form is shown directly.
      expect(find.text('Create reminder'), findsOneWidget);
      expect(find.text('Medication'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(3), '0');
      await tester.tap(find.text('Create reminder'));
      await tester.pump();

      expect(find.text('Give the reminder a name'), findsOneWidget);
      expect(find.text('Enter 1 or more'), findsOneWidget);
    });

    testWidgets('the medication list is only offered for medications',
        (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ReminderProvider(),
          child: const MaterialApp(home: ReminderFormScreen()),
        ),
      );
      expect(find.text('Medications to choose from (optional)'), findsOneWidget);

      await tester.tap(find.text('Water'));
      await tester.pump();
      expect(find.text('Medications to choose from (optional)'), findsNothing);
    });
  });
}
