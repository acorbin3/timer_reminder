import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../providers/reminder_provider.dart';
import '../screens/alarm_screen.dart';
import 'notification_service.dart';
import 'reminder_service.dart';

/// Shows the alarm screen whenever a reminder is due while the app is in the
/// foreground, and routes notification actions to the provider.
///
/// A reminder stays due until it is answered, so an alarm missed while the
/// app was closed shows as soon as the app is opened, however late.
class AlarmCoordinator with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> navigatorKey;
  final ReminderProvider provider;

  AlarmCoordinator({required this.navigatorKey, required this.provider});

  Timer? _timer;
  ReceivePort? _changesPort;
  bool _presenting = false;
  bool _foreground = true;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;

    NotificationService.onEvent = _onEvent;
    _listenForBackgroundChanges();

    await provider.loadData();

    final launch = await NotificationService.instance.launchEvent();
    if (launch != null) await _onEvent(launch, fromLaunch: true);

    // Start from a clean slate: also clears alerts queued by older versions,
    // which used different notification ids.
    await NotificationService.instance.cancelAll();
    await provider.rescheduleAllReminders();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) => check());
    check();

    await provider.requestNotificationPermission();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _changesPort?.close();
    IsolateNameServer.removePortNameMapping(reminderChangedPortName);
    if (NotificationService.onEvent == _onEvent) {
      NotificationService.onEvent = null;
    }
  }

  /// Snooze and Skip on a notification are handled in a background isolate,
  /// which then pings this port so the UI catches up.
  void _listenForBackgroundChanges() {
    final port = ReceivePort();
    IsolateNameServer.removePortNameMapping(reminderChangedPortName);
    IsolateNameServer.registerPortWithName(
        port.sendPort, reminderChangedPortName);
    port.listen((_) => provider.loadData());
    _changesPort = port;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _onResumed();
  }

  Future<void> _onResumed() async {
    // The database may have changed while the app was in the background.
    await provider.loadData();
    check();
    await provider.rescheduleAllReminders(cancelExisting: false);
    await provider.refreshNotificationStatus();
  }

  Future<void> _onEvent(
    NotificationEvent event, {
    bool fromLaunch = false,
  }) async {
    try {
      await provider.loadData();
      final reminder = provider.reminderById(event.reminderId);
      if (reminder == null) return;

      final due = provider.dueTimeFor(reminder);
      final isDue = due != null && !due.isAfter(DateTime.now());

      switch (event.action) {
        case ReminderAction.open:
          break;
        case ReminderAction.taken:
          // Launch details can be replayed, so only trust them while due.
          if (fromLaunch && !isDue) break;
          // With medication options, the alarm screen asks which was taken.
          if (isDue && reminder.medicationOptionList.isNotEmpty) break;
          await provider.applyNotificationEvent(event);
        case ReminderAction.skip:
        case ReminderAction.snooze:
          if (fromLaunch && !isDue) break;
          await provider.applyNotificationEvent(event);
      }
    } catch (e) {
      debugPrint('[ALARM] Notification action failed: $e');
    }
    check();
  }

  /// Shows the alarm for the longest-waiting due reminder, one at a time.
  /// The next one shows when that screen closes.
  Future<void> check() async {
    if (!_foreground || _presenting || !provider.hasLoaded) return;
    if (AlarmScreen.isShowing) return;
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;

    final due = provider.dueReminders();
    if (due.isEmpty) return;
    final reminder = due.first;
    final dueAt = provider.dueTimeFor(reminder)!;

    _presenting = true;
    try {
      // Swap the sounding notification for a silent one: the alarm screen
      // plays the sound itself.
      await ReminderService.instance.syncReminder(reminder);
      await NotificationService.instance.showActiveAlarm(
        reminder,
        provider.getReminderTypeById(reminder.reminderTypeId),
        dueAt,
      );
      if (!navigator.mounted) return;
      // A leftover "marked as taken" message must not sit on top of an alarm.
      final context = navigator.context;
      if (context.mounted) ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      await navigator.push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) =>
              AlarmScreen(reminderId: reminder.id!, dueAt: dueAt),
        ),
      );
    } catch (e) {
      debugPrint('[ALARM] Could not show alarm: $e');
    } finally {
      _presenting = false;
    }
    check();
  }
}
