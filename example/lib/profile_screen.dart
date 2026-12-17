import 'dart:convert';

import 'package:file_picker/file_picker.dart';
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
  const ProfileScreen({super.key, required this.client, this.deviceId});

  final Obd2Client client;

  /// The connected adapter's ID, passed to captureProfile.
  final String? deviceId;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  AdapterProfile? _profile;
  String? _error;

  /// UTC time the capture finished. Goes into the suggested file name.
  DateTime? _capturedAt;

  /// Problems that stopped the last Copy JSON or Save to file.
  List<ProfileProblem>? _shareProblems;
  bool _running = false;

  /// Copies the profile as JSON. Refuses to copy when the check finds errors,
  /// and shows them instead.
  Future<void> _copyJson(AdapterProfile profile) async {
    final check = checkForSharing(profile);
    if (!check.ok) {
      setState(() => _shareProblems = check.errors);
      return;
    }
    await Clipboard.setData(ClipboardData(text: profileJsonText(profile)));
    if (!mounted) return;
    setState(() => _shareProblems = null);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Copied profile JSON')));
  }

  /// Saves the profile as JSON under the suggested file name. Runs the same
  /// privacy check as Copy JSON first, and does nothing if the user cancels.
  Future<void> _saveFile(AdapterProfile profile) async {
    final check = checkForSharing(profile);
    if (!check.ok) {
      setState(() => _shareProblems = check.errors);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await FilePicker.saveFile(
        fileName: _suggestedFileName(profile),
        bytes: utf8.encode(profileJsonText(profile)),
        mimeType: 'application/json',
      );
      if (!mounted || saved == null) return;
      setState(() => _shareProblems = null);
      messenger.showSnackBar(
        SnackBar(content: Text('Saved ${saved.pathSegments.last}')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('Save failed: $e')));
    }
  }

  String _suggestedFileName(AdapterProfile profile) =>
      adapterProfileFileName(profile, _capturedAt ?? DateTime.now());

  Future<void> _go() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final profile = await widget.client.captureProfile(
        deviceId: widget.deviceId,
      );
      if (mounted) {
        setState(() {
          _profile = profile;
          _capturedAt = DateTime.now().toUtc();
          _shareProblems = null;
        });
      }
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
      // SafeArea keeps the list clear of the system navigation bar in landscape.
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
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
              Text(
                'Error: $_error',
                style: TextStyle(color: theme.colorScheme.error),
              ),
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
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _saveFile(profile),
                    icon: const Icon(Icons.save_alt, size: 16),
                    label: const Text('Save to file'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SelectableText(
                profile.toText(),
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 8),
              Text(
                'File name: ${_suggestedFileName(profile)}',
                style: theme.textTheme.bodySmall,
              ),
              if (_shareProblems != null) ...[
                const SizedBox(height: 16),
                Text(
                  'Not copied or saved: the profile holds data that must not be '
                  'shared.',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                for (final p in _shareProblems!)
                  Text(
                    '${p.path}: ${p.message}',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
