import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/reminder.dart';
import '../models/reminder_type.dart';
import '../providers/reminder_provider.dart';
import '../utils/formatters.dart';
import '../widgets/medicine_autocomplete_field.dart';

enum IntervalUnit {
  seconds(1, 'Seconds'),
  minutes(60, 'Minutes'),
  hours(3600, 'Hours'),
  days(86400, 'Days');

  final int inSeconds;
  final String label;
  const IntervalUnit(this.inSeconds, this.label);
}

class ReminderFormScreen extends StatefulWidget {
  final Reminder? reminder;

  const ReminderFormScreen({super.key, this.reminder});

  /// Shortest interval that can be saved. Anything shorter would bring the
  /// alarm back before it could be dismissed.
  static const int minIntervalSeconds = 10;

  /// Splits a stored interval into the largest unit that divides it evenly.
  static (int, IntervalUnit) splitInterval(int seconds) {
    for (final unit in IntervalUnit.values.reversed) {
      if (seconds >= unit.inSeconds && seconds % unit.inSeconds == 0) {
        return (seconds ~/ unit.inSeconds, unit);
      }
    }
    return (seconds, IntervalUnit.seconds);
  }

  @override
  State<ReminderFormScreen> createState() => _ReminderFormScreenState();
}

class _ReminderFormScreenState extends State<ReminderFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _intervalController;
  late final TextEditingController _optionsController;

  ReminderCategory _category = ReminderCategory.medication;
  IntervalUnit _unit = IntervalUnit.hours;
  WaterReminderBehavior _behavior = WaterReminderBehavior.continuous;
  bool _isActive = true;
  bool _trackHistory = true;
  bool _trackHistoryTouched = false;
  bool _quietHours = false;
  QuietTime _quietStart = const QuietTime(hour: 22, minute: 0);
  QuietTime _quietEnd = const QuietTime(hour: 6, minute: 0);
  DateTime? _endDate;
  String? _sound;
  bool _saving = false;

  bool get _isEditing => widget.reminder != null;

  @override
  void initState() {
    super.initState();
    final reminder = widget.reminder;
    var intervalValue = 4;

    if (reminder != null) {
      _category = context.read<ReminderProvider>().categoryOf(reminder);
      final (value, unit) =
          ReminderFormScreen.splitInterval(reminder.intervalSeconds);
      intervalValue = value;
      _unit = unit;
      _behavior = reminder.behavior;
      _isActive = reminder.isActive;
      _trackHistory = reminder.trackHistory;
      _trackHistoryTouched = true;
      _endDate = reminder.endDate;
      _sound = reminder.notificationSound;
      final start = reminder.quietHoursStart;
      final end = reminder.quietHoursEnd;
      if (start != null && end != null) {
        _quietHours = true;
        _quietStart = start;
        _quietEnd = end;
      }
    }

    _titleController = TextEditingController(text: reminder?.title ?? '');
    _descriptionController =
        TextEditingController(text: reminder?.description ?? '');
    _intervalController =
        TextEditingController(text: intervalValue.toString());
    _optionsController =
        TextEditingController(text: reminder?.medicationOptions ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _intervalController.dispose();
    _optionsController.dispose();
    super.dispose();
  }

  int? get _intervalSeconds {
    final value = int.tryParse(_intervalController.text.trim());
    if (value == null || value < 1) return null;
    return value * _unit.inSeconds;
  }

  void _setInterval(int value, IntervalUnit unit) {
    setState(() {
      _intervalController.text = value.toString();
      _unit = unit;
    });
  }

  void _setCategory(ReminderCategory category) {
    setState(() {
      _category = category;
      // Sensible default: water reminders rarely need a history.
      if (!_trackHistoryTouched) {
        _trackHistory = category != ReminderCategory.water;
      }
    });
  }

  Future<void> _pickQuietTime({required bool start}) async {
    final initial = start ? _quietStart : _quietEnd;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    );
    if (time == null) return;
    setState(() {
      final picked = QuietTime(hour: time.hour, minute: time.minute);
      if (start) {
        _quietStart = picked;
      } else {
        _quietEnd = picked;
      }
    });
  }

  Future<void> _pickEndDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _endDate;
    final date = await showDatePicker(
      context: context,
      // An end date already in the past would otherwise crash the picker.
      initialDate: current != null && !current.isBefore(today) ? current : today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365 * 2)),
      helpText: 'Last day of this reminder',
    );
    if (date != null) setState(() => _endDate = date);
  }

  Future<void> _pickSound() async {
    try {
      // On iOS, FileType.audio opens the music library, whose songs are
      // mostly protected and cannot be played. Pick from Files instead.
      final result = Platform.isIOS
          ? await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ['mp3', 'm4a', 'wav', 'aac', 'caf'],
            )
          : await FilePicker.platform.pickFiles(type: FileType.audio);
      final path = result?.files.single.path;
      if (path != null) setState(() => _sound = path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the file picker.')),
      );
    }
  }

  Future<void> _delete() async {
    final provider = context.read<ReminderProvider>();
    final navigator = Navigator.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${widget.reminder!.title}"?'),
        content: const Text(
          'This also deletes its history. To stop the alerts but keep the '
          'history, pause the reminder instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await provider.deleteReminder(widget.reminder!.id!);
    navigator.pop();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final provider = context.read<ReminderProvider>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final existing = widget.reminder;
    final now = DateTime.now();

    try {
      final typeId = existing != null && provider.categoryOf(existing) == _category
          ? existing.reminderTypeId
          : await provider.typeIdForCategory(_category);
      final description = _descriptionController.text.trim();
      final options = _category == ReminderCategory.medication
          ? _optionsController.text
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .join(', ')
          : '';

      final reminder = Reminder(
        id: existing?.id,
        reminderTypeId: typeId,
        title: _titleController.text.trim(),
        description: description.isEmpty ? null : description,
        intervalSeconds: _intervalSeconds!,
        isActive: _isActive,
        trackHistory: _trackHistory,
        endDate: _endDate,
        quietHoursStart: _quietHours ? _quietStart : null,
        quietHoursEnd: _quietHours ? _quietEnd : null,
        waterBehavior: _behavior,
        notificationSound: _sound,
        medicationOptions: options.isEmpty ? null : options,
        startDate: existing?.startDate ?? now,
        // Resuming from the form starts a fresh interval.
        lastTriggered: existing != null && (existing.isActive || !_isActive)
            ? existing.lastTriggered ?? now
            : now,
        snoozedUntil: existing?.snoozedUntil,
      );

      if (existing == null) {
        await provider.addReminder(reminder);
      } else {
        await provider.updateReminder(reminder);
      }
      navigator.pop();
    } catch (e) {
      debugPrint('[FORM] Save failed: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the reminder.')),
      );
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReminderProvider>();
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final settings = provider.settings;
    final globalQuiet = settings.useGlobalQuietHours &&
        settings.globalQuietHoursStart != null &&
        settings.globalQuietHoursEnd != null;
    final showSeconds = kDebugMode || _unit == IntervalUnit.seconds;
    final isMedication = _category == ReminderCategory.medication;

    Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(0, 24, 0, 8),
          child: Text(
            text,
            style: textTheme.titleSmall?.copyWith(color: scheme.primary),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit reminder' : 'New reminder'),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete',
              onPressed: _delete,
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(
                _isEditing ? 'Save changes' : 'Create reminder',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ReminderCategory>(
                segments: const [
                  ButtonSegment(
                    value: ReminderCategory.medication,
                    icon: Icon(Icons.medication),
                    label: Text('Medication'),
                  ),
                  ButtonSegment(
                    value: ReminderCategory.water,
                    icon: Icon(Icons.water_drop),
                    label: Text('Water'),
                  ),
                  ButtonSegment(
                    value: ReminderCategory.custom,
                    icon: Icon(Icons.alarm),
                    label: Text('Other'),
                  ),
                ],
                selected: {_category},
                showSelectedIcon: false,
                onSelectionChanged: (value) => _setCategory(value.first),
              ),
            ),
            const SizedBox(height: 16),
            MedicineAutocompleteField(
              controller: _titleController,
              // Medicine names are only suggested for medication reminders.
              enabled: isMedication,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: isMedication ? 'e.g. Pain medication' : null,
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Give the reminder a name'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descriptionController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. Take with food',
              ),
            ),
            if (isMedication) ...[
              const SizedBox(height: 16),
              MedicineAutocompleteField(
                controller: _optionsController,
                commaSeparated: true,
                decoration: const InputDecoration(
                  labelText: 'Medications to choose from (optional)',
                  hintText: 'Tylenol, Ibuprofen',
                  helperText:
                      'Separate with commas. You pick which one you took '
                      'each time, handy when alternating.',
                  helperMaxLines: 2,
                ),
              ),
            ],
            sectionTitle('Remind me every'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 96,
                  child: TextFormField(
                    controller: _intervalController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    textAlign: TextAlign.center,
                    style: textTheme.titleLarge,
                    onChanged: (_) => setState(() {}),
                    validator: (_) {
                      final seconds = _intervalSeconds;
                      if (seconds == null) return 'Enter 1 or more';
                      if (seconds < ReminderFormScreen.minIntervalSeconds) {
                        return 'Min ${ReminderFormScreen.minIntervalSeconds} s';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<IntervalUnit>(
                    initialValue: _unit,
                    items: [
                      for (final unit in IntervalUnit.values)
                        if (unit != IntervalUnit.seconds || showSeconds)
                          DropdownMenuItem(
                            value: unit,
                            child: Text(unit.label),
                          ),
                    ],
                    onChanged: (unit) {
                      if (unit != null) setState(() => _unit = unit);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final (value, unit) in const [
                  (30, IntervalUnit.minutes),
                  (1, IntervalUnit.hours),
                  (4, IntervalUnit.hours),
                  (6, IntervalUnit.hours),
                  (8, IntervalUnit.hours),
                ])
                  ActionChip(
                    label: Text(formatInterval(value * unit.inSeconds)),
                    onPressed: () => _setInterval(value, unit),
                  ),
              ],
            ),
            sectionTitle('If I don\'t respond'),
            RadioGroup<WaterReminderBehavior>(
              groupValue: _behavior,
              onChanged: (value) {
                if (value != null) setState(() => _behavior = value);
              },
              child: const Column(
                children: [
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: WaterReminderBehavior.continuous,
                    title: Text('Keep reminding me'),
                    subtitle: Text('Alert again every interval until I respond'),
                  ),
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: WaterReminderBehavior.resetOnCheck,
                    title: Text('Remind me once'),
                    subtitle: Text(
                        'One alert, then wait. The timer restarts when I respond'),
                  ),
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: WaterReminderBehavior.pauseUntilResumed,
                    title: Text('Remind me once, then pause'),
                    subtitle: Text(
                        'After I mark it done, it stays off until I resume it'),
                  ),
                ],
              ),
            ),
            sectionTitle('Options'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep a history'),
              subtitle: const Text('Log each time it is taken or skipped'),
              value: _trackHistory,
              onChanged: (value) => setState(() {
                _trackHistory = value;
                _trackHistoryTouched = true;
              }),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Quiet hours for this reminder'),
              subtitle: Text(
                _quietHours
                    ? 'No alerts between these times'
                    : globalQuiet
                        ? 'Using the app\'s quiet hours, '
                            '${formatQuietTime(settings.globalQuietHoursStart!)} to '
                            '${formatQuietTime(settings.globalQuietHoursEnd!)}'
                        : 'Alerts at any time of day',
              ),
              value: _quietHours,
              onChanged: (value) => setState(() => _quietHours = value),
            ),
            if (_quietHours) ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickQuietTime(start: true),
                      child: Text('From ${formatQuietTime(_quietStart)}'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickQuietTime(start: false),
                      child: Text('Until ${formatQuietTime(_quietEnd)}'),
                    ),
                  ),
                ],
              ),
              if (_quietStart == _quietEnd)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'From and Until are the same, so this has no effect.',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('End date'),
              subtitle: Text(
                _endDate == null
                    ? 'Runs until you pause or delete it'
                    : 'Last day: ${DateFormat.yMMMEd().format(_endDate!)}',
              ),
              trailing: _endDate == null
                  ? const Icon(Icons.calendar_today)
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Remove end date',
                      onPressed: () => setState(() => _endDate = null),
                    ),
              onTap: _pickEndDate,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Alarm sound'),
              subtitle: Text(
                _sound == null
                    ? 'Default'
                    : '${_sound!.split('/').last} (in-app alarm only)',
              ),
              trailing: _sound == null
                  ? const Icon(Icons.music_note)
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Use the default sound',
                      onPressed: () => setState(() => _sound = null),
                    ),
              onTap: _pickSound,
            ),
            if (_isEditing)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active'),
                subtitle: const Text('Turn off to pause this reminder'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
          ],
        ),
      ),
    );
  }
}
