import 'package:flutter/material.dart';

/// Lets the user tick which of a reminder's medications they took.
/// Mutates [selected] and calls [onChanged].
class MedicationOptionChips extends StatelessWidget {
  final List<String> options;
  final Set<String> selected;

  /// What was recorded last time, shown as a hint for alternating doses.
  final String? lastTaken;
  final VoidCallback onChanged;

  const MedicationOptionChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.lastTaken,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final last = lastTaken;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('What are you taking?', style: textTheme.titleMedium),
        if (last != null && last.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Last time: $last',
            style: textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              FilterChip(
                label: Text(option, style: const TextStyle(fontSize: 16)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                selected: selected.contains(option),
                onSelected: (value) {
                  if (value) {
                    selected.add(option);
                  } else {
                    selected.remove(option);
                  }
                  onChanged();
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// Asks which medications were taken. Returns the note to log, an empty
/// string if none were ticked, or null if the sheet was dismissed.
Future<String?> pickMedicationOptions(
  BuildContext context, {
  required String title,
  required List<String> options,
  String? lastTaken,
}) {
  final selected = <String>{};
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              MedicationOptionChips(
                options: options,
                selected: selected,
                lastTaken: lastTaken,
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(context, selected.join(', ')),
                  icon: const Icon(Icons.check),
                  label: const Text('Mark as Taken'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
