import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:obd2_kit/obd2_kit.dart';

import 'profile_share.dart';

/// Captures and shows the adapter profile of the connected adapter.
///
/// Go runs [Obd2Client.captureProfile] and shows the result as text. Copy JSON
/// copies the profile as JSON, after the privacy check passes. Submit is not
/// wired up yet: it is greyed out until profile submission is built.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.client,
    this.deviceId,
  });

  final Obd2Client client;

  /// The connected adapter's ID, passed to captureProfile.
  final String? deviceId;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  AdapterProfile? _profile;
  String? _error;
  List<ProfileProblem>? _copyProblems;
  bool _running = false;

  /// Copies the profile as JSON. Refuses to copy when the check finds errors,
  /// and shows them instead.
  Future<void> _copyJson(AdapterProfile profile) async {
    final check = checkForSharing(profile);
    if (!check.ok) {
      setState(() => _copyProblems = check.errors);
      return;
    }
    await Clipboard.setData(ClipboardData(text: profileJsonText(profile)));
    if (!mounted) return;
    setState(() => _copyProblems = null);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied profile JSON')));
  }

  Future<void> _go() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final profile = await widget.client.captureProfile(
        deviceId: widget.deviceId,
      );
      if (mounted) setState(() => _profile = profile);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Adapter profile')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          const Text(
            'Reads the adapter only: its identity, its set-up replies and its '
            'BLE layout. No vehicle data and no device ID.',
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _running ? null : _go,
            child: _running
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Go'),
          ),
          const SizedBox(height: 8),
          const FilledButton(
            onPressed: null,
            child: Text('Submit profile (not yet available)'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text('Error: $_error', style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (profile != null) ...[
            const Divider(height: 32),
            Row(
              children: [
                Expanded(
                  child: Text('Result', style: theme.textTheme.titleMedium),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copyJson(profile),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy JSON'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              profile.toText(),
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            if (_copyProblems != null) ...[
              const SizedBox(height: 16),
              Text(
                'Not copied: the profile holds data that must not be shared.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              for (final p in _copyProblems!)
                Text(
                  '${p.path}: ${p.message}',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
