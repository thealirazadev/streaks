import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:streaks/app/theme/app_theme.dart';
import 'package:streaks/core/today.dart';
import 'package:streaks/features/habits/presentation/habit_list_screen.dart';

/// Root widget: `MaterialApp` with the light/dark theme and the habit list
/// as the home screen. Must be mounted under a `ProviderScope` (see
/// `main.dart`).
///
/// Also re-checks the date whenever the app comes back to the foreground:
/// the midnight timer in `todayKeyProvider` does not run while the app is
/// suspended, so a phone picked up the next morning would otherwise show
/// yesterday as today.
class StreaksApp extends ConsumerStatefulWidget {
  const StreaksApp({super.key});

  @override
  ConsumerState<StreaksApp> createState() => _StreaksAppState();
}

class _StreaksAppState extends ConsumerState<StreaksApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(todayKeyProvider.notifier).refresh(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'streaks',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: const HabitListScreen(),
    );
  }
}
