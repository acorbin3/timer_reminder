enum WaterReminderBehavior {
  /// Alert again every interval until the user responds.
  continuous,

  /// Alert once, then wait for the user. The timer restarts on response.
  resetOnCheck,

  /// Like [resetOnCheck], but the reminder pauses itself once marked taken.
  pauseUntilResumed,
}

class QuietTime {
  final int hour;
  final int minute;

  const QuietTime({required this.hour, required this.minute});

  factory QuietTime.fromDateTime(DateTime dateTime) {
    return QuietTime(hour: dateTime.hour, minute: dateTime.minute);
  }

  /// Parses the stored `H:M` form. Returns null for anything malformed.
  static QuietTime? tryParse(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return QuietTime(hour: hour, minute: minute);
  }

  int get minutesOfDay => hour * 60 + minute;

  String toStorage() => '$hour:$minute';

  @override
  bool operator ==(Object other) =>
      other is QuietTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

class Reminder {
  final int? id;
  final int reminderTypeId;
  final String title;
  final String? description;
  final int intervalSeconds;
  final bool isActive;
  final DateTime? startDate;

  /// Last day the reminder runs (inclusive). Only the date part is used.
  final DateTime? endDate;
  final QuietTime? quietHoursStart;
  final QuietTime? quietHoursEnd;

  /// When the timer last restarted. The reminder is due one interval later.
  final DateTime? lastTriggered;

  /// Set while snoozed: the reminder is due at this time instead.
  final DateTime? snoozedUntil;
  final WaterReminderBehavior? waterBehavior;
  final bool trackHistory;

  /// Path of a custom sound file for the in-app alarm.
  final String? notificationSound;

  /// Comma-separated list like "Tylenol,Ibuprofen".
  final String? medicationOptions;

  Reminder({
    this.id,
    required this.reminderTypeId,
    required this.title,
    this.description,
    required this.intervalSeconds,
    this.isActive = true,
    this.startDate,
    this.endDate,
    this.quietHoursStart,
    this.quietHoursEnd,
    this.lastTriggered,
    this.snoozedUntil,
    this.waterBehavior,
    this.trackHistory = true,
    this.notificationSound,
    this.medicationOptions,
  });

  WaterReminderBehavior get behavior =>
      waterBehavior ?? WaterReminderBehavior.continuous;

  Duration get interval => Duration(seconds: intervalSeconds);

  List<String> get medicationOptionList => (medicationOptions ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'reminderTypeId': reminderTypeId,
      'title': title,
      'description': description,
      'intervalSeconds': intervalSeconds,
      'isActive': isActive ? 1 : 0,
      'startDate': startDate?.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'quietHoursStart': quietHoursStart?.toStorage(),
      'quietHoursEnd': quietHoursEnd?.toStorage(),
      'lastTriggered': lastTriggered?.toIso8601String(),
      'snoozedUntil': snoozedUntil?.toIso8601String(),
      'waterBehavior': waterBehavior?.name,
      'trackHistory': trackHistory ? 1 : 0,
      'notificationSound': notificationSound,
      'medicationOptions': medicationOptions,
    };
  }

  factory Reminder.fromMap(Map<String, dynamic> map) {
    // Support both intervalSeconds (new) and intervalMinutes (old).
    final intervalSeconds = map['intervalSeconds'] as int? ??
        (map['intervalMinutes'] as int? ?? 60) * 60;

    return Reminder(
      id: map['id'] as int?,
      reminderTypeId: map['reminderTypeId'] as int,
      title: map['title'] as String,
      description: map['description'] as String?,
      intervalSeconds: intervalSeconds < 1 ? 1 : intervalSeconds,
      isActive: (map['isActive'] as int?) == 1,
      startDate: _parseDate(map['startDate']),
      endDate: _parseDate(map['endDate']),
      quietHoursStart: QuietTime.tryParse(map['quietHoursStart'] as String?),
      quietHoursEnd: QuietTime.tryParse(map['quietHoursEnd'] as String?),
      lastTriggered: _parseDate(map['lastTriggered']),
      snoozedUntil: _parseDate(map['snoozedUntil']),
      waterBehavior: map['waterBehavior'] != null
          ? WaterReminderBehavior.values.firstWhere(
              (e) => e.name == map['waterBehavior'],
              orElse: () => WaterReminderBehavior.continuous,
            )
          : null,
      trackHistory: (map['trackHistory'] as int?) != 0,
      notificationSound: map['notificationSound'] as String?,
      medicationOptions: map['medicationOptions'] as String?,
    );
  }

  static DateTime? _parseDate(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  /// [clearSnooze] is needed because passing null keeps the current value.
  Reminder copyWith({
    int? id,
    int? reminderTypeId,
    String? title,
    String? description,
    int? intervalSeconds,
    bool? isActive,
    DateTime? startDate,
    DateTime? endDate,
    QuietTime? quietHoursStart,
    QuietTime? quietHoursEnd,
    DateTime? lastTriggered,
    DateTime? snoozedUntil,
    bool clearSnooze = false,
    WaterReminderBehavior? waterBehavior,
    bool? trackHistory,
    String? notificationSound,
    String? medicationOptions,
  }) {
    return Reminder(
      id: id ?? this.id,
      reminderTypeId: reminderTypeId ?? this.reminderTypeId,
      title: title ?? this.title,
      description: description ?? this.description,
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      isActive: isActive ?? this.isActive,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      quietHoursStart: quietHoursStart ?? this.quietHoursStart,
      quietHoursEnd: quietHoursEnd ?? this.quietHoursEnd,
      lastTriggered: lastTriggered ?? this.lastTriggered,
      snoozedUntil: clearSnooze ? null : (snoozedUntil ?? this.snoozedUntil),
      waterBehavior: waterBehavior ?? this.waterBehavior,
      trackHistory: trackHistory ?? this.trackHistory,
      notificationSound: notificationSound ?? this.notificationSound,
      medicationOptions: medicationOptions ?? this.medicationOptions,
    );
  }
}
