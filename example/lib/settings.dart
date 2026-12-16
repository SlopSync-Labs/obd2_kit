import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted tester-app settings: theme mode and live-watch poll interval.
class AppSettings {
  static const _themeModeKey = 'theme_mode';
  static const _pollIntervalMsKey = 'poll_interval_ms';

  static const defaultPollInterval = Duration(seconds: 1);

  static Future<ThemeMode> loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_themeModeKey);
    return ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );
  }

  static Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode.name);
  }

  static Future<Duration> loadPollInterval() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_pollIntervalMsKey);
    return ms != null ? Duration(milliseconds: ms) : defaultPollInterval;
  }

  static Future<void> savePollInterval(Duration interval) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_pollIntervalMsKey, interval.inMilliseconds);
  }
}

/// Modal sheet for adjusting theme mode and live-watch poll interval.
class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.pollInterval,
    required this.onPollIntervalChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final Duration pollInterval;
  final ValueChanged<Duration> onPollIntervalChanged;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late ThemeMode _themeMode = widget.themeMode;
  late double _pollIntervalMs = widget.pollInterval.inMilliseconds.toDouble();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Settings', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            Text('Theme', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ButtonSegment(value: ThemeMode.system, label: Text('System')),
              ],
              selected: {_themeMode},
              onSelectionChanged: (selection) {
                final mode = selection.first;
                setState(() => _themeMode = mode);
                widget.onThemeModeChanged(mode);
              },
            ),
            const SizedBox(height: 24),
            Text(
              'Live watch poll interval: ${(_pollIntervalMs / 1000).toStringAsFixed(2)}s',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Slider(
              min: 250,
              max: 5000,
              divisions: (5000 - 250) ~/ 250,
              value: _pollIntervalMs,
              onChanged: (value) => setState(() => _pollIntervalMs = value),
              onChangeEnd: (value) {
                widget.onPollIntervalChanged(Duration(milliseconds: value.round()));
              },
            ),
          ],
        ),
      ),
    );
  }
}
