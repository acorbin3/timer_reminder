import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/reminder_provider.dart';
import 'screens/dashboard_screen.dart';
import 'services/alarm_coordinator.dart';
import 'services/notification_service.dart';
import 'services/reminder_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await NotificationService.instance.initialize();
  } catch (e) {
    // The app is still usable in the foreground without notifications.
    debugPrint('[MAIN] Notifications unavailable: $e');
  }
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _provider = ReminderProvider();
  late final AlarmCoordinator _coordinator;

  @override
  void initState() {
    super.initState();
    _coordinator =
        AlarmCoordinator(navigatorKey: _navigatorKey, provider: _provider);
    // After the first frame, so the permission prompt appears over the app
    // rather than over a blank launch screen.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _coordinator.start();
      await ReminderService.instance.initializeBackgroundTasks();
    });
  }

  @override
  void dispose() {
    _coordinator.dispose();
    _provider.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.blue,
      brightness: brightness,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        scrolledUnderElevation: 2,
      ),
      inputDecorationTheme:
          const InputDecorationTheme(border: OutlineInputBorder()),
      snackBarTheme:
          const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _provider,
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'Timer Reminder',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const DashboardScreen(),
      ),
    );
  }
}
