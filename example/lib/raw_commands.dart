import 'package:flutter/material.dart';

/// One command offered in the raw command box, with what it does.
class RawCommandInfo {
  const RawCommandInfo(this.command, this.meaning, this.notes);

  final String command;
  final String meaning;
  final String notes;
}

/// The commands the raw box documents. The in-app sheet and
/// `example/README.md` both use this list, so keep them in step by editing
/// only here.
const rawCommandReference = <RawCommandInfo>[
  RawCommandInfo('ATI', 'Adapter identification', 'Reply like `ELM327 v2.2`.'),
  RawCommandInfo('ATRV', 'Battery voltage at the OBD port', 'Reply like `12.4V`.'),
  RawCommandInfo('ATD', 'Reset settings to defaults', 'Headers off, spaces on.'),
  RawCommandInfo(
    'ATWS',
    'Warm start (software reset)',
    'The library runs this at connect. Keeps the BLE link.',
  ),
  RawCommandInfo(
    'ATZ',
    'Full reset',
    'Power-cycles the chip. On many clones this drops the BLE link. Avoid.',
  ),
  RawCommandInfo(
    'ATE0 / ATE1',
    'Command echo off / on',
    'The library runs `ATE0` at connect.',
  ),
  RawCommandInfo(
    'ATL0 / ATL1',
    'Line feeds off / on',
    'The library runs `ATL0` at connect.',
  ),
  RawCommandInfo(
    'ATS0 / ATS1',
    'Spaces between hex bytes off / on',
    'With `ATS0` a reply looks like `410C1AF8`, not `41 0C 1A F8`.',
  ),
  RawCommandInfo(
    'ATH0 / ATH1',
    'Response headers off / on',
    'With `ATH1` each line starts with the CAN ID (for example `7E8`) or the '
        'KWP header (`48 6B 11`).',
  ),
  RawCommandInfo(
    'ATSP0',
    'Auto-detect the protocol',
    'The library runs this at connect. `ATSPn` picks protocol `n`.',
  ),
  RawCommandInfo(
    'ATDP',
    'Show the protocol in use',
    'Tells you whether the car uses CAN or KWP.',
  ),
  RawCommandInfo(
    '0100',
    'Mode 01: PIDs 01 to 20 supported',
    'Reply is a bitmask of supported PIDs.',
  ),
  RawCommandInfo(
    '010C',
    'Mode 01: engine RPM',
    'Decode: ((A × 256) + B) / 4 rpm.',
  ),
  RawCommandInfo(
    '010D',
    'Mode 01: vehicle speed',
    'Decode: A km/h.',
  ),
  RawCommandInfo(
    '0105',
    'Mode 01: coolant temperature',
    'Decode: A − 40 °C.',
  ),
  RawCommandInfo(
    '0902',
    'Mode 09: VIN',
    'Multi-line reply. The first read after connect can return '
        '`UNABLE TO CONNECT`; the app retries once.',
  ),
];

/// Replies to expect from the adapter, shown in the sheet and README.
const rawReplyReference = <RawCommandInfo>[
  RawCommandInfo('OK', 'Command accepted', ''),
  RawCommandInfo('?', 'Adapter did not understand the command', ''),
  RawCommandInfo('NO DATA', 'The car did not answer', ''),
  RawCommandInfo(
    'UNABLE TO CONNECT',
    'No protocol found yet',
    'Often clears on a second try.',
  ),
  RawCommandInfo(
    'SEARCHING...',
    'Protocol detection in progress',
    'Followed by the reply, or an error.',
  ),
];

/// Bottom sheet listing the raw box commands and the replies to expect.
class RawCommandSheet extends StatelessWidget {
  const RawCommandSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Raw commands', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Changes from ATS, ATH and ATD stay in effect until you send '
              'ATD or reconnect. Read VIN restores them after it runs.',
            ),
            const SizedBox(height: 12),
            for (final c in rawCommandReference) _CommandRow(info: c),
            const Divider(height: 32),
            Text('Replies', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final r in rawReplyReference) _CommandRow(info: r),
          ],
        ),
      ),
    );
  }
}

class _CommandRow extends StatelessWidget {
  const _CommandRow({required this.info});

  final RawCommandInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.command,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(info.meaning),
          if (info.notes.isNotEmpty)
            Text(
              info.notes,
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
