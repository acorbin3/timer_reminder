import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/medication_log.dart';
import '../providers/reminder_provider.dart';
import '../utils/formatters.dart';
import '../widgets/log_action.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  Future<void> _confirmDelete(
    BuildContext context,
    ReminderProvider provider,
    MedicationLog log,
    String title,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text(
          '$title · ${logActionLabel(log.action)} at '
          '${formatTime(log.timestamp)}.\n\n'
          'The reminder\'s timer is not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm == true && log.id != null) await provider.deleteLog(log.id!);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReminderProvider>();
    final scheme = Theme.of(context).colorScheme;
    final groups = _groupByDate(provider.allLogs);
    final dates = groups.keys.toList();

    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: dates.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history, size: 64, color: scheme.outline),
                    const SizedBox(height: 16),
                    Text(
                      'No history yet',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Doses you mark as taken, skip or snooze show up here.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: dates.length,
              itemBuilder: (context, index) {
                final date = dates[index];
                final logs = groups[date]!;
                final taken =
                    logs.where((l) => l.action == LogAction.taken).length;

                return Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _formatDate(date),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Text(
                              '$taken taken',
                              style:
                                  TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      for (final log in logs)
                        Builder(builder: (context) {
                          final title = provider
                                  .reminderById(log.reminderId)
                                  ?.title ??
                              'Deleted reminder';
                          return ListTile(
                            leading: LogActionIcon(log.action),
                            title: Text(title),
                            subtitle: Text([
                              logActionLabel(log.action),
                              if (log.action != LogAction.snoozed &&
                                  (log.notes ?? '').isNotEmpty)
                                log.notes!,
                              if (log.action == LogAction.snoozed &&
                                  (log.notes ?? '').isNotEmpty)
                                log.notes!.replaceFirst('Snoozed for ', ''),
                              if ((log.dosageAmount ?? '').isNotEmpty)
                                log.dosageAmount!,
                            ].join(' · ')),
                            trailing: Text(formatTime(log.timestamp)),
                            onLongPress: () =>
                                _confirmDelete(context, provider, log, title),
                          );
                        }),
                      const SizedBox(height: 8),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Map<DateTime, List<MedicationLog>> _groupByDate(List<MedicationLog> logs) {
    final grouped = <DateTime, List<MedicationLog>>{};
    for (final log in logs) {
      final date = DateTime(
        log.timestamp.year,
        log.timestamp.month,
        log.timestamp.day,
      );
      grouped.putIfAbsent(date, () => []).add(log);
    }
    return grouped;
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (date == today) return 'Today';
    if (date == yesterday) return 'Yesterday';
    return DateFormat.yMMMMEEEEd().format(date);
  }
}
