import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted tester-app settings: theme mode, live-watch poll interval, and
/// whether to show raw adapter responses alongside function results.
class AppSettings {
  static const _themeModeKey = 'theme_mode';
  static const _pollIntervalMsKey = 'poll_interval_ms';
  static const _showRawKey = 'show_raw_responses';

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

  static Future<bool> loadShowRaw() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_showRawKey) ?? false;
  }

  static Future<void> saveShowRaw(bool show) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showRawKey, show);
  }
}

/// Modal sheet for adjusting theme mode, live-watch poll interval, and raw
/// response display.
class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.pollInterval,
    required this.onPollIntervalChanged,
    required this.showRaw,
    required this.onShowRawChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final Duration pollInterval;
  final ValueChanged<Duration> onPollIntervalChanged;
  final bool showRaw;
  final ValueChanged<bool> onShowRawChanged;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late ThemeMode _themeMode = widget.themeMode;
  late double _pollIntervalMs = widget.pollInterval.inMilliseconds.toDouble();
  late bool _showRaw = widget.showRaw;

  @override
  Widget build(BuildContext context) {
    // Scrolls so the sheet fits a short landscape screen, where the content
    // is taller than the space the bottom sheet gets.
    return SafeArea(
      child: SingleChildScrollView(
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
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show raw adapter response'),
              subtitle: const Text(
                'Display the commands sent and raw replies under each function result.',
              ),
              value: _showRaw,
              onChanged: (value) {
                setState(() => _showRaw = value);
                widget.onShowRawChanged(value);
              },
            ),
          ],
        ),
      ),
    );
  }
}
