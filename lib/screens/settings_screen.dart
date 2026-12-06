import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../models/reminder.dart';
import '../providers/reminder_provider.dart';
import '../utils/formatters.dart';

/// Settings save as soon as they change; there is no save button to forget.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _defaultStart = QuietTime(hour: 22, minute: 0);
  static const _defaultEnd = QuietTime(hour: 6, minute: 0);

  Future<QuietTime?> _pickTime(BuildContext context, QuietTime initial) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    );
    return time == null ? null : QuietTime(hour: time.hour, minute: time.minute);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReminderProvider>();
    final settings = provider.settings;
    final scheme = Theme.of(context).colorScheme;
    final start = settings.globalQuietHoursStart ?? _defaultStart;
    final end = settings.globalQuietHoursEnd ?? _defaultEnd;

    void save({bool? enabled, QuietTime? newStart, QuietTime? newEnd}) {
      provider.updateSettings(AppSettings(
        useGlobalQuietHours: enabled ?? settings.useGlobalQuietHours,
        globalQuietHoursStart: newStart ?? start,
        globalQuietHoursEnd: newEnd ?? end,
      ));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.bedtime),
            title: const Text('Quiet hours'),
            subtitle: const Text(
              'No alerts during these hours. A reminder that comes due '
              'waits until they end. Reminders with their own quiet hours '
              'use those instead.',
            ),
            isThreeLine: true,
            value: settings.useGlobalQuietHours,
            onChanged: (value) => save(enabled: value),
          ),
          if (settings.useGlobalQuietHours) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 24),
              title: const Text('From'),
              trailing: Text(
                formatQuietTime(start),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              onTap: () async {
                final picked = await _pickTime(context, start);
                if (picked != null) save(newStart: picked);
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 24),
              title: const Text('Until'),
              trailing: Text(
                formatQuietTime(end),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              onTap: () async {
                final picked = await _pickTime(context, end);
                if (picked != null) save(newEnd: picked);
              },
            ),
            if (start == end)
              Padding(
                padding: const EdgeInsets.only(left: 72, right: 24, top: 4),
                child: Text(
                  'From and Until are the same, so quiet hours have no effect.',
                  style: TextStyle(color: scheme.error),
                ),
              ),
          ],
          const Divider(height: 32),
          ListTile(
            leading: Icon(
              provider.notificationsEnabled
                  ? Icons.notifications_active
                  : Icons.notifications_off,
              color: provider.notificationsEnabled ? null : scheme.error,
            ),
            title: const Text('Notifications'),
            subtitle: Text(
              provider.notificationsEnabled
                  ? 'On. Reminders alert you even when the app is closed.'
                  : 'Off. Reminders can only alert you while the app is open.',
            ),
            trailing: provider.notificationsEnabled
                ? null
                : FilledButton.tonal(
                    onPressed: provider.requestNotificationPermission,
                    child: const Text('Turn on'),
                  ),
          ),
        ],
      ),
    );
  }
}
