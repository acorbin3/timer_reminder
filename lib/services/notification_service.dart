import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/app_settings.dart';
import '../models/reminder.dart';
import '../models/reminder_type.dart';
import 'reminder_service.dart';
import 'schedule_calculator.dart';

enum ReminderAction { open, taken, skip, snooze }

/// What the user did with a notification.
class NotificationEvent {
  final int reminderId;
  final ReminderAction action;
  final int snoozeMinutes;

  const NotificationEvent(
    this.reminderId,
    this.action, {
    this.snoozeMinutes = 0,
  });

  /// Reads a plugin response. Returns null if the payload is unusable.
  static NotificationEvent? fromResponse(NotificationResponse response) {
    final reminderId = parseReminderId(response.payload);
    if (reminderId == null) return null;
    return fromAction(reminderId, response.actionId);
  }

  static NotificationEvent fromAction(int reminderId, String? actionId) {
    if (actionId == NotificationService.actionTaken) {
      return NotificationEvent(reminderId, ReminderAction.taken);
    }
    if (actionId == NotificationService.actionSkip) {
      return NotificationEvent(reminderId, ReminderAction.skip);
    }
    if (actionId != null && actionId.startsWith('snooze_')) {
      final minutes = int.tryParse(actionId.substring('snooze_'.length));
      if (minutes != null && minutes > 0) {
        return NotificationEvent(
          reminderId,
          ReminderAction.snooze,
          snoozeMinutes: minutes,
        );
      }
    }
    return NotificationEvent(reminderId, ReminderAction.open);
  }

  /// Payloads are JSON (`{"r": 12}`). Older builds wrote `12|3|Title|...`.
  static int? parseReminderId(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map && decoded['r'] is int) return decoded['r'] as int;
      if (decoded is int) return decoded;
    } on FormatException {
      // Not JSON: fall through to the legacy format.
    }
    return int.tryParse(payload.split('|').first);
  }
}

/// Name of the port the running app listens on for changes made by a
/// notification action that was handled in the background isolate.
const String reminderChangedPortName = 'timer_reminder.reminder_changed';

/// Handles action buttons that do not open the app (Snooze, Skip). The plugin
/// runs this in a separate isolate, so it writes to the database directly and
/// then tells the running app (if any) to reload.
@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse response) async {
  final event = NotificationEvent.fromResponse(response);
  if (event == null || event.action == ReminderAction.open) return;
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await ReminderService.instance.applyEvent(event);
  } catch (e) {
    debugPrint('[NOTIFICATION] Background action failed: $e');
  }
  IsolateNameServer.lookupPortByName(reminderChangedPortName)
      ?.send(event.reminderId);
}

class NotificationService {
  static final NotificationService instance = NotificationService._init();
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  NotificationService._init();

  static const String actionTaken = 'mark_taken';
  static const String actionSkip = 'skip';

  static const String _alarmChannelId = 'alarm_channel';
  static const String _alarmChannelName = 'Alarm Reminders';
  static const String _activeChannelId = 'active_alarm_channel';
  static const String _activeChannelName = 'Alarm in progress';
  static const String _iosCategory = 'reminder_actions';

  /// Each reminder owns ten notification ids: [ScheduleCalculator
  /// .maxQueuedAlerts] queued alerts, plus one for the alarm showing in-app.
  static const int _idsPerReminder = 10;
  static const int _activeSlot = 9;

  static int _notificationId(int reminderId, int slot) =>
      reminderId * _idsPerReminder + slot;

  /// Called on the main isolate when the user taps a notification or one of
  /// its actions that opens the app.
  static void Function(NotificationEvent event)? onEvent;

  bool _timeZonesReady = false;
  bool _initialized = false;

  void _ensureTimeZones() {
    if (_timeZonesReady) return;
    tz_data.initializeTimeZones();
    _timeZonesReady = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  Future<void> initialize() async {
    if (_initialized) return;
    _ensureTimeZones();

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    final iosSettings = DarwinInitializationSettings(
      // Asked for later, once the UI is on screen.
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          _iosCategory,
          actions: [
            // Foreground actions are delivered to the running app, so they
            // need no background isolate set-up in the AppDelegate.
            DarwinNotificationAction.plain(
              actionTaken,
              'Mark as Taken',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              'snooze_10',
              'Snooze 10 min',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              actionSkip,
              'Skip',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );

    await _plugin.initialize(
      InitializationSettings(android: androidSettings, iOS: iosSettings),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    final android = _android;
    if (android != null) {
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          _alarmChannelId,
          _alarmChannelName,
          description: 'Alerts when a reminder is due',
          importance: Importance.max,
          playSound: true,
          sound: const RawResourceAndroidNotificationSound('alarm_sound'),
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 1000, 500, 1000]),
          showBadge: true,
          enableLights: true,
          ledColor: const Color(0xFFFF0000),
          audioAttributesUsage: AudioAttributesUsage.alarm,
        ),
      );
      // Android takes sound from the channel, not the notification, so the
      // notification that accompanies the in-app alarm needs a silent channel
      // or the alarm would sound twice.
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          _activeChannelId,
          _activeChannelName,
          description: 'Shown while an alarm is ringing in the app',
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
        ),
      );
    }
    _initialized = true;
  }

  void _onResponse(NotificationResponse response) {
    final event = NotificationEvent.fromResponse(response);
    if (event != null) onEvent?.call(event);
  }

  /// The action the app was launched with, if a notification started it.
  Future<NotificationEvent?> launchEvent() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details == null || !details.didNotificationLaunchApp) return null;
      if (response == null) return null;
      return NotificationEvent.fromResponse(response);
    } catch (e) {
      debugPrint('[NOTIFICATION] Could not read launch details: $e');
      return null;
    }
  }

  Future<bool> requestPermissions() async {
    try {
      final android = await _android?.requestNotificationsPermission();
      final ios = await _ios?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return (android ?? true) && (ios ?? true);
    } catch (e) {
      debugPrint('[NOTIFICATION] Permission request failed: $e');
      return false;
    }
  }

  /// Whether the OS will show this app's notifications. True when unknown.
  Future<bool> areNotificationsEnabled() async {
    try {
      final android = _android;
      if (android != null) {
        return await android.areNotificationsEnabled() ?? true;
      }
      final ios = _ios;
      if (ios != null) {
        return (await ios.checkPermissions())?.isEnabled ?? true;
      }
    } catch (e) {
      debugPrint('[NOTIFICATION] Could not check permission: $e');
    }
    return true;
  }

  static String _payload(Reminder reminder, DateTime due) =>
      jsonEncode({'r': reminder.id, 't': due.millisecondsSinceEpoch});

  static String _body(Reminder reminder, ReminderType? type) {
    final description = reminder.description;
    if (description != null && description.isNotEmpty) return description;
    return type?.name ?? 'Reminder due';
  }

  /// Android shows at most three actions, and truncates long labels.
  static const List<AndroidNotificationAction> _androidActions = [
    // Opens the app so medication options can be picked if there are any.
    AndroidNotificationAction(
      actionTaken,
      'Taken',
      showsUserInterface: true,
      cancelNotification: false,
    ),
    AndroidNotificationAction('snooze_10', 'Snooze 10m'),
    AndroidNotificationAction(actionSkip, 'Skip'),
  ];

  /// Replaces the reminder's queued alerts with the ones it needs now.
  ///
  /// With [cancelExisting] false nothing is removed first, so an alert that
  /// is already on screen and unanswered stays there. Use that for
  /// background top-ups.
  Future<void> syncReminder(
    Reminder reminder,
    ReminderType? type, {
    AppSettings? settings,
    bool cancelExisting = true,
  }) async {
    final reminderId = reminder.id;
    if (reminderId == null) return;
    try {
      if (cancelExisting) await cancelReminder(reminderId);

      final now = DateTime.now();
      final alerts =
          ScheduleCalculator.upcomingAlerts(reminder, now, settings: settings);
      if (alerts.isEmpty) return;

      _ensureTimeZones();
      final repeats = reminder.behavior == WaterReminderBehavior.continuous;

      for (var slot = 0; slot < alerts.length; slot++) {
        final at = alerts[slot];
        final isLast = slot == alerts.length - 1;
        final details = NotificationDetails(
          android: AndroidNotificationDetails(
            _alarmChannelId,
            _alarmChannelName,
            channelDescription: 'Alerts when a reminder is due',
            importance: Importance.max,
            priority: Priority.max,
            color: _parseColor(type?.color),
            fullScreenIntent: true,
            category: AndroidNotificationCategory.alarm,
            visibility: NotificationVisibility.public,
            autoCancel: false,
            ongoing: true,
            audioAttributesUsage: AudioAttributesUsage.alarm,
            // A repeat alert goes away when the next one arrives, so an
            // unanswered reminder shows one notification rather than a pile.
            timeoutAfter:
                repeats && !isLast ? reminder.intervalSeconds * 1000 : null,
            when: at.millisecondsSinceEpoch,
            showWhen: true,
            usesChronometer: true,
            actions: _androidActions,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            // Bundled in the iOS app; iOS plays at most 30 seconds.
            sound: 'alarm.caf',
            categoryIdentifier: _iosCategory,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        );
        await _schedule(
          _notificationId(reminderId, slot),
          reminder.title,
          _body(reminder, type),
          at,
          details,
          _payload(reminder, at),
        );
      }
    } catch (e) {
      // A scheduling failure must never block marking a reminder as taken.
      debugPrint('[NOTIFICATION] Could not schedule ${reminder.title}: $e');
    }
  }

  Future<void> _schedule(
    int id,
    String title,
    String body,
    DateTime at,
    NotificationDetails details,
    String payload,
  ) async {
    // The instant is what matters; tz.UTC avoids needing the device zone name.
    final when = tz.TZDateTime.from(at, tz.UTC);
    Future<void> schedule(AndroidScheduleMode mode) => _plugin.zonedSchedule(
          id,
          title,
          body,
          when,
          details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: payload,
        );
    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (e) {
      // Exact alarms can be refused by the OS; a slightly late alert is
      // better than none.
      debugPrint('[NOTIFICATION] Exact schedule failed ($e), using inexact');
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  /// Silent notification shown while the alarm screen is up, so the reminder
  /// is also visible (with its actions) in the notification shade.
  Future<void> showActiveAlarm(
    Reminder reminder,
    ReminderType? type,
    DateTime due,
  ) async {
    final reminderId = reminder.id;
    if (reminderId == null) return;
    try {
      await _plugin.show(
        _notificationId(reminderId, _activeSlot),
        reminder.title,
        _body(reminder, type),
        NotificationDetails(
          android: AndroidNotificationDetails(
            _activeChannelId,
            _activeChannelName,
            channelDescription: 'Shown while an alarm is ringing in the app',
            importance: Importance.low,
            priority: Priority.low,
            color: _parseColor(type?.color),
            category: AndroidNotificationCategory.alarm,
            visibility: NotificationVisibility.public,
            playSound: false,
            enableVibration: false,
            autoCancel: false,
            ongoing: true,
            onlyAlertOnce: true,
            when: due.millisecondsSinceEpoch,
            showWhen: true,
            usesChronometer: true,
            actions: _androidActions,
          ),
          iOS: const DarwinNotificationDetails(
            // The alarm screen is already in front of the user.
            presentAlert: false,
            presentBanner: false,
            presentList: true,
            presentBadge: false,
            presentSound: false,
            categoryIdentifier: _iosCategory,
          ),
        ),
        payload: _payload(reminder, due),
      );
    } catch (e) {
      debugPrint('[NOTIFICATION] Could not show active alarm: $e');
    }
  }

  Future<void> cancelActiveAlarm(int reminderId) async {
    try {
      await _plugin.cancel(_notificationId(reminderId, _activeSlot));
    } catch (e) {
      debugPrint('[NOTIFICATION] Could not cancel active alarm: $e');
    }
  }

  static Color? _parseColor(String? colorString) {
    if (colorString == null) return null;
    final hex = colorString.replaceAll('#', '');
    final value = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
    if (value == null || (hex.length != 6 && hex.length != 8)) return null;
    return Color(value);
  }

  /// Removes every queued and displayed notification of one reminder.
  Future<void> cancelReminder(int reminderId) async {
    try {
      for (var slot = 0; slot < _idsPerReminder; slot++) {
        await _plugin.cancel(_notificationId(reminderId, slot));
      }
    } catch (e) {
      debugPrint('[NOTIFICATION] Could not cancel reminder $reminderId: $e');
    }
  }

  Future<void> cancelAll() async {
    try {
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('[NOTIFICATION] Could not cancel notifications: $e');
    }
  }
}
