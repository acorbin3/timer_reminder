import 'package:intl/intl.dart';

import '../models/reminder.dart';

String _plural(num value, String unit) {
  final text = value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(1);
  return '$text $unit${value == 1 ? '' : 's'}';
}

/// "45 seconds", "30 minutes", "1.5 hours", "2 days".
String formatInterval(int seconds) {
  if (seconds < 60) return _plural(seconds, 'second');
  if (seconds < 3600) return _plural(seconds / 60, 'minute');
  if (seconds < 86400) return _plural(seconds / 3600, 'hour');
  return _plural(seconds / 86400, 'day');
}

/// A ticking countdown: "2d 3h", "1h 20m", "4m 05s", "12s".
String formatCountdown(Duration duration) {
  if (duration.isNegative) duration = Duration.zero;
  final days = duration.inDays;
  final hours = duration.inHours % 24;
  final minutes = duration.inMinutes % 60;
  final seconds = duration.inSeconds % 60;
  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  if (minutes > 0) return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
  return '${seconds}s';
}

/// How long something has been waiting: "just now", "3 min", "1 hr 5 min".
String formatElapsed(Duration duration) {
  if (duration.inSeconds < 60) return 'just now';
  if (duration.inMinutes < 60) return '${duration.inMinutes} min ago';
  if (duration.inHours < 24) {
    final minutes = duration.inMinutes % 60;
    return minutes == 0
        ? '${duration.inHours} hr ago'
        : '${duration.inHours} hr $minutes min ago';
  }
  return '${_plural(duration.inDays, 'day')} ago';
}

String formatTime(DateTime time) => DateFormat.jm().format(time);

String formatQuietTime(QuietTime time) =>
    formatTime(DateTime(2000, 1, 1, time.hour, time.minute));

/// "3:30 PM" today, otherwise "Tomorrow 6:00 AM" or "Mon 6:00 AM".
String formatDayAndTime(DateTime time, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(time.year, time.month, time.day);
  final days = day.difference(today).inHours / 24;
  if (days.round() == 0) return formatTime(time);
  if (days.round() == 1) return 'Tomorrow ${formatTime(time)}';
  if (days.round() == -1) return 'Yesterday ${formatTime(time)}';
  if (days.round().abs() < 7) return '${DateFormat.E().format(time)} ${formatTime(time)}';
  return '${DateFormat.MMMd().format(time)} ${formatTime(time)}';
}
