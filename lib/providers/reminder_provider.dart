import 'package:flutter/foundation.dart';

import '../models/app_settings.dart';
import '../models/medication_log.dart';
import '../models/reminder.dart';
import '../models/reminder_type.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../services/reminder_service.dart';
import '../services/schedule_calculator.dart';

class ReminderProvider with ChangeNotifier {
  final _reminderService = ReminderService.instance;
  final _db = DatabaseService.instance;

  List<Reminder> _reminders = [];
  List<ReminderType> _reminderTypes = [];
  List<MedicationLog> _allLogs = [];
  AppSettings _settings = const AppSettings();

  bool _hasLoaded = false;
  bool _notificationsEnabled = true;
  String? _loadError;

  List<Reminder> get reminders => _reminders;
  List<ReminderType> get reminderTypes => _reminderTypes;
  List<MedicationLog> get allLogs => _allLogs;
  AppSettings get settings => _settings;

  /// False until the first load finishes. Later reloads keep the old data on
  /// screen, so the UI does not flash a spinner on every change.
  bool get hasLoaded => _hasLoaded;
  bool get notificationsEnabled => _notificationsEnabled;
  String? get loadError => _loadError;

  List<MedicationLog> get todayLogs {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    return _allLogs.where((l) => !l.timestamp.isBefore(startOfDay)).toList();
  }

  Future<void> loadData() async {
    try {
      final reminders = await _db.getAllReminders();
      final types = await _db.getAllReminderTypes();
      final logs = await _db.getAllLogs();
      final settings = await _db.getSettings();
      _reminders = reminders;
      _reminderTypes = types;
      _allLogs = logs;
      _settings = settings;
      _loadError = null;
    } catch (e) {
      debugPrint('Error loading data: $e');
      _loadError = 'Could not load your reminders.';
    } finally {
      _hasLoaded = true;
      notifyListeners();
    }
  }

  Future<void> refreshNotificationStatus() async {
    final enabled =
        await NotificationService.instance.areNotificationsEnabled();
    if (enabled != _notificationsEnabled) {
      _notificationsEnabled = enabled;
      notifyListeners();
    }
  }

  Future<void> requestNotificationPermission() async {
    await NotificationService.instance.requestPermissions();
    await refreshNotificationStatus();
  }

  // --- Timing ------------------------------------------------------------

  DateTime? dueTimeFor(Reminder reminder, [DateTime? now]) =>
      ScheduleCalculator.dueTime(
        reminder,
        now ?? DateTime.now(),
        settings: _settings,
      );

  bool isDueNow(Reminder reminder, [DateTime? now]) =>
      ScheduleCalculator.isDueNow(
        reminder,
        now ?? DateTime.now(),
        settings: _settings,
      );

  QuietWindow? quietWindowFor(Reminder reminder) =>
      ScheduleCalculator.quietWindow(reminder, _settings);

  /// Reminders that are due and waiting for the user, longest waiting first.
  List<Reminder> dueReminders([DateTime? now]) {
    final at = now ?? DateTime.now();
    final due = _reminders.where((r) => isDueNow(r, at)).toList();
    due.sort((a, b) => dueTimeFor(a, at)!.compareTo(dueTimeFor(b, at)!));
    return due;
  }

  Reminder? reminderById(int id) {
    for (final reminder in _reminders) {
      if (reminder.id == id) return reminder;
    }
    return null;
  }

  // --- Reminders ---------------------------------------------------------

  Future<void> addReminder(Reminder reminder) async {
    await _reminderService.createReminder(reminder);
    await loadData();
  }

  Future<void> updateReminder(Reminder reminder) async {
    await _reminderService.updateReminder(reminder);
    await loadData();
  }

  Future<void> deleteReminder(int reminderId) async {
    await _reminderService.deleteReminder(reminderId);
    await loadData();
  }

  Future<MedicationLog?> markTaken(
    int reminderId, {
    String? notes,
    String? dosageAmount,
  }) async {
    final log = await _reminderService.markReminderTaken(
      reminderId,
      notes: notes,
      dosageAmount: dosageAmount,
    );
    await loadData();
    return log;
  }

  Future<void> skipReminder(int reminderId) async {
    await _reminderService.skipReminder(reminderId);
    await loadData();
  }

  Future<void> snoozeReminder(int reminderId, int minutes) async {
    await _reminderService.snoozeReminder(reminderId, minutes);
    await loadData();
  }

  Future<void> restartTimer(int reminderId) async {
    await _reminderService.restartTimer(reminderId);
    await loadData();
  }

  Future<void> setActive(int reminderId, bool active) async {
    await _reminderService.setActive(reminderId, active);
    await loadData();
  }

  /// Undoes an action by restoring the reminder and removing its log entry.
  Future<void> restore(Reminder previous, MedicationLog? log) async {
    await _reminderService.restore(previous, log);
    await loadData();
  }

  Future<void> applyNotificationEvent(NotificationEvent event) async {
    await _reminderService.applyEvent(event);
    await loadData();
  }

  Future<void> rescheduleAllReminders({bool cancelExisting = true}) async {
    await _reminderService.rescheduleAll(cancelExisting: cancelExisting);
  }

  // --- Types -------------------------------------------------------------

  ReminderType? getReminderTypeById(int id) {
    for (final type in _reminderTypes) {
      if (type.id == id) return type;
    }
    return null;
  }

  ReminderCategory categoryOf(Reminder reminder) =>
      getReminderTypeById(reminder.reminderTypeId)?.category ??
      ReminderCategory.custom;

  /// The type to file a reminder of [category] under, created on first use.
  Future<int> typeIdForCategory(ReminderCategory category) async {
    for (final type in _reminderTypes) {
      if (type.category == category && type.id != null) return type.id!;
    }
    final created = await _db.createReminderType(switch (category) {
      ReminderCategory.medication => ReminderType(
          name: 'Medication',
          category: category,
          color: '#FF5722',
          priority: 10,
        ),
      ReminderCategory.water => ReminderType(
          name: 'Water',
          category: category,
          color: '#2196F3',
          priority: 1,
        ),
      ReminderCategory.custom => ReminderType(
          name: 'Reminder',
          category: category,
          color: '#607D8B',
          priority: 5,
        ),
    });
    _reminderTypes = [..._reminderTypes, created];
    return created.id!;
  }

  // --- Logs --------------------------------------------------------------

  List<MedicationLog> getLogsForReminder(int reminderId) {
    return _allLogs.where((log) => log.reminderId == reminderId).toList();
  }

  /// The most recent time this reminder was marked taken.
  MedicationLog? lastTakenLog(int reminderId) {
    for (final log in _allLogs) {
      if (log.reminderId == reminderId && log.action == LogAction.taken) {
        return log;
      }
    }
    return null;
  }

  Future<void> deleteLog(int logId) async {
    await _db.deleteLog(logId);
    await loadData();
  }

  // --- Settings ----------------------------------------------------------

  Future<void> updateSettings(AppSettings settings) async {
    await _db.updateSettings(settings);
    _settings = settings;
    notifyListeners();
    // Global quiet hours change when every reminder may alert.
    await _reminderService.rescheduleAll();
  }

  List<Reminder> get activeReminders =>
      _reminders.where((r) => r.isActive).toList();

  List<Reminder> get inactiveReminders =>
      _reminders.where((r) => !r.isActive).toList();
}
