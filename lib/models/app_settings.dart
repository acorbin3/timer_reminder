import 'reminder.dart';

class AppSettings {
  final QuietTime? globalQuietHoursStart;
  final QuietTime? globalQuietHoursEnd;
  final bool useGlobalQuietHours;

  const AppSettings({
    this.globalQuietHoursStart,
    this.globalQuietHoursEnd,
    this.useGlobalQuietHours = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'globalQuietHoursStart': globalQuietHoursStart?.toStorage(),
      'globalQuietHoursEnd': globalQuietHoursEnd?.toStorage(),
      'useGlobalQuietHours': useGlobalQuietHours ? 1 : 0,
    };
  }

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    return AppSettings(
      globalQuietHoursStart:
          QuietTime.tryParse(map['globalQuietHoursStart'] as String?),
      globalQuietHoursEnd:
          QuietTime.tryParse(map['globalQuietHoursEnd'] as String?),
      useGlobalQuietHours: (map['useGlobalQuietHours'] as int?) == 1,
    );
  }
}
