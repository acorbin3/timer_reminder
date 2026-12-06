# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

A Flutter application for managing medication reminders and water intake tracking, specifically designed for post-tonsillectomy care. The app supports recurring timers, background notifications, medication logging with notes, and customizable quiet hours.

**Package**: `com.corbin.timer_reminder` (Android), `com.backflippedstudios.timerreminder` (iOS)
**Dart SDK**: ^3.8.1
**Platforms**: Android, iOS, Linux, macOS, Windows, Web

## Development Commands

### Running the App
```bash
flutter run                    # Run on connected device/emulator
flutter run -d <device-id>     # Run on specific device
flutter run --release          # Run release build
```

### Building
```bash
flutter build apk              # Build Android APK
flutter build appbundle        # Build Android App Bundle
flutter clean                  # Clean build artifacts before building
```

### Testing
```bash
flutter test                   # Run all tests
flutter analyze                # Run static analysis
```

## Architecture

### Project Structure
```
lib/
├── main.dart                  # App entry point, theme, provider and coordinator setup
├── models/                    # Data models
│   ├── reminder.dart          # Reminder model with quiet hours support
│   ├── reminder_type.dart     # Reminder categories and types
│   ├── medication_log.dart    # Log entries for tracking
│   └── app_settings.dart      # App-wide settings
├── services/                  # Business logic services
│   ├── database_service.dart  # SQLite database operations
│   ├── notification_service.dart # Notification scheduling
│   ├── reminder_service.dart  # Reminder actions (taken/skip/snooze) and background task
│   ├── schedule_calculator.dart # Pure timing rules: due time, quiet hours, queued alerts
│   ├── alarm_coordinator.dart # Shows the alarm screen when something is due; routes notification actions
│   └── alarm_sound_service.dart # Alarm sound playback
├── providers/                 # State management
│   └── reminder_provider.dart # App-wide state with ChangeNotifier
├── screens/                   # UI screens
│   ├── dashboard_screen.dart  # Main dashboard
│   ├── alarm_screen.dart      # Full-screen alarm with actions
│   ├── reminder_form_screen.dart # Add/edit reminders
│   ├── history_screen.dart    # View all medication logs
│   └── settings_screen.dart   # App settings
├── data/common_medicines.dart # Medicine names suggested while typing, and the matching rules
├── utils/formatters.dart      # Interval, countdown and time formatting
└── widgets/                   # Reusable components (medication chips, log icons, medicine autocomplete field)
```

### Key Dependencies
- **provider**: ^6.1.1 (State management)
- **sqflite**: ^2.3.0 (Local database)
- **flutter_local_notifications**: ^17.0.0 (Notifications)
- **workmanager**: ^0.9.0 (Background tasks)
- **intl**: ^0.19.0 (Date/time formatting)
- **timezone**: ^0.9.2 (Timezone support)
- **audioplayers**: ^6.1.0 (Alarm sound playback)

### Data Models

**Reminder**: Core model for reminders
- Support for recurring intervals (minutes)
- Quiet hours configuration (start/end times)
- Water reminder behaviors: continuous, resetOnCheck, pauseUntilResumed
- Optional end dates
- Track history flag to enable/disable logging

**ReminderType**: Categories for different reminder types
- Custom colors and priority levels
- Notification sound configuration
- Categories: water, medication, custom

**MedicationLog**: Log entries for tracking
- Actions: taken, skipped, snoozed
- Optional notes and dosage amounts
- Timestamp tracking

### Services

**ScheduleCalculator**: every timing rule, with no I/O (unit tested in `test/schedule_calculator_test.dart`)
- `dueTime()`: `snoozedUntil`, else `lastTriggered + interval`, pushed out of quiet hours; null if paused or past the end date. A time in the past means "due and waiting".
- `isDueNow()`: due and not currently in quiet hours
- `upcomingAlerts()`: the future alert times to queue with the OS
- Quiet hours: the reminder's own if both ends are set, otherwise the global ones from settings

**DatabaseService**: SQLite database operations
- CRUD operations for reminders, types, and logs
- Foreign keys are not enforced by sqflite, so `deleteReminder` deletes the logs itself

**NotificationService**: all notification operations
- `syncReminder()` queues a reminder's upcoming alerts (ids `reminderId * 10 + slot`)
- `showActiveAlarm()` shows a silent notification while the alarm screen is up (separate silent channel, because Android takes sound from the channel)
- Actions: mark taken (opens the app), snooze 5/10/15 and skip (handled in a background isolate by `notificationTapBackground`, which writes to the database and pings the running app through an `IsolateNameServer` port)

**ReminderService**: reminder actions
- `markReminderTaken`, `skipReminder`, `snoozeReminder`, `restartTimer`, `setActive`, `restore` (undo)
- Each one updates the database and re-queues that reminder's alerts
- Workmanager task every 15 minutes tops up queued alerts without cancelling ones on screen

**AlarmCoordinator**: foreground alarm
- Checks once a second (only while the app is resumed) and shows `AlarmScreen` for the longest-waiting due reminder, one at a time
- Handles notification taps/actions and the app-launch action

**AlarmSoundService**: Alarm audio playback
- Loops until stopped; plays the reminder's custom sound file if set, else the bundled one

### State Management

Uses **Provider** pattern with ChangeNotifier:
- `ReminderProvider`: Central state management
- Exposes reminders, logs, reminder types and settings
- `hasLoaded` is false only until the first load; reloads never blank the UI

## Android Configuration

### Gradle Setup
- **NDK Version**: 27.0.12077973
- **Java Version**: 17 (required for core library desugaring)
- **Core Library Desugaring**: Enabled for modern Java APIs

### Permissions (AndroidManifest.xml)
- `RECEIVE_BOOT_COMPLETED`: Restart reminders after device reboot
- `VIBRATE`: Notification vibration
- `WAKE_LOCK`: Keep device awake for notifications
- `SCHEDULE_EXACT_ALARM`: Precise notification timing
- `POST_NOTIFICATIONS`: Android 13+ notification permission
- `USE_EXACT_ALARM`: Exact alarm scheduling

### Notification Receivers
- `ScheduledNotificationReceiver`: Handle scheduled notifications
- `ScheduledNotificationBootReceiver`: Restore notifications after reboot

### Release signing and Play listing
- Package `com.corbin.timer_reminder`, Play name "Timer Reminder: Meds & Water"
- Release builds are signed with the upload key in `secrets/upload-keystore.jks` (alias `upload`), read through `android/key.properties`. Both are gitignored; without them a release build is debug-signed and Play rejects it.
- Launcher icon: adaptive (`mipmap-anydpi-v26/ic_launcher.xml`, foreground and background PNGs) plus legacy PNGs
- Play listing text and images live in `store/play/metadata/android/en-US/` (fastlane `upload_to_play_store` layout); raw captures in `store/play/captures/`
- Build with `devlock build -- flutter build appbundle --release`; the same build number is used on both stores

## iOS Configuration

- **Bundle ID**: `com.backflippedstudios.timerreminder` (Android keeps `com.corbin.timer_reminder`), team `362XERNY5Q`, deployment target iOS 15
- **App Store Connect**: app ID `6843784911`, store name "Timer Reminder: Meds & Water"; listing text and screenshots live in `store/appstore/`
- The app uses the UIScene lifecycle (`UIApplicationSceneManifest` in `Info.plist`, plugins registered in `didInitializeImplicitFlutterEngine`). iOS 27 kills an app built with the iOS 27 SDK at launch without it; the iOS 26 simulators do not, so this only shows on a real device.
- `AppDelegate.swift` sets the notification-centre delegate and the plugin registrant callback that `flutter_local_notifications` needs for taps and actions
- Notifications use the bundled `ios/Runner/alarm.caf` (24 seconds; iOS caps notification sounds at 30) and the time-sensitive entitlement in `Runner.entitlements`
- The silent "active alarm" notification sets `presentBanner: false`, otherwise iOS shows a banner over the alarm screen
- `Podfile` sets `Pod::PICKER_MEDIA = false` and `Pod::PICKER_AUDIO = false`: without them `file_picker` links a photo picker and App Store Connect rejects the upload for a missing `NSPhotoLibraryUsageDescription`. The custom-sound picker uses the Files picker on iOS.
- Workmanager is not set up on iOS (registration fails and is ignored); queued alerts cover it
- With Xcode 27 and Flutter 3.44, `flutter build ios --simulator` fails in `lipo -verify_arch`. Build the simulator app with `xcodebuild ... -sdk iphonesimulator ARCHS=arm64 ONLY_ACTIVE_ARCH=NO` instead. Device archives are not affected.

## Important Implementation Details

### Alarm System Architecture

A reminder is **due** from its due time until the user answers it (taken, skip or snooze). There is no time window and no "awaiting acknowledgment" flag: due-ness is derived from `lastTriggered`/`snoozedUntil`, so an alarm missed while the app was closed shows as soon as the app opens. (The `awaitingAcknowledgment` column still exists in the database but is unused.)

**In-App Alarm (Foreground)**:
- `AlarmCoordinator` shows the full-screen `AlarmScreen` with looping sound
- The screen cannot be backed out of; it closes itself if the reminder is answered elsewhere
- The sounding OS notification is swapped for a silent one while it is up

**OS Notification (Background)**:
- Queued ahead with `zonedSchedule()`, full-screen intent
- "Keep reminding" reminders queue the next 6 alerts, each timing out when the next arrives; the other behaviours queue one

### Quiet Hours Implementation
- Custom `QuietTime` class (not Flutter's TimeOfDay) to avoid naming conflicts
- Handles overnight quiet hours (e.g., 10pm-6am spans midnight)
- A reminder that comes due in quiet hours alerts when they end
- Global quiet hours (Settings) apply to reminders without their own

### Water Reminder Behaviors
Shown in the form as "If I don't respond". Responding always restarts the timer from now.
1. **Continuous** ("Keep reminding me"): alert again every interval until answered
2. **Reset on Check** ("Remind me once"): one alert, then wait
3. **Pause Until Resumed** ("Remind me once, then pause"): pauses itself when marked taken

### Background Tasks
- Workmanager tops up queued alerts every 15 minutes (Android)
- Registration failures are ignored; queued alerts cover the app without it

### Alarm Screen & Notification Actions
Users can interact via the full-screen alarm or notification:
- **Mark as Taken**: Log the medication, reset timer based on water behavior
- **Skip**: Dismiss without logging, schedule next alarm
- **Snooze**: Delay for 5, 10, or 15 minutes

The alarm screen displays:
- How long ago the reminder was due
- When it was last taken (if tracking enabled)
- Medication option chips (if configured), with what was taken last time

### History Tracking
- Optional per-reminder (some reminders don't need history)
- Water reminders typically have tracking disabled
- Medication reminders keep full history with notes

## Testing Notes

When testing notifications:
- Grant notification permissions on first launch
- Background notifications require exact alarm permissions on Android 12+
- Test quiet hours with different time ranges
- Verify notifications persist after app closure
- Test different water reminder behaviors

## Future Enhancements

Potential features to add:
- Multiple notification sounds per reminder type
- Medication dosage tracking graphs
- Export history to CSV
- Reminder templates
- Multi-user support for families
