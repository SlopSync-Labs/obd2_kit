import 'dart:io';

import 'package:obd2_kit/src/obd_adapter_profile.dart';

/// Checks an adapter profile file before it is shared or committed:
///
///     dart run obd2_kit:check_profile <file>
///
/// Prints OK (with any notes) or each problem with its field path. Exit
/// codes: 0 OK, 1 problems found, 2 usage or unreadable file.
void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run obd2_kit:check_profile <file>');
    exit(2);
  }
  final path = args.single;
  final String text;
  try {
    text = File(path).readAsStringSync();
  } on FileSystemException catch (e) {
    stderr.writeln('cannot read $path: ${e.message}');
    exit(2);
  }

  final check = AdapterProfile.parse(text);
  for (final note in check.notes) {
    stdout.writeln('note: $note');
  }
  if (check.ok) {
    stdout.writeln('OK');
    exit(0);
  }
  for (final error in check.errors) {
    stdout.writeln('error: $error');
  }
  stdout.writeln('FAILED: ${check.errors.length} problem(s)');
  exit(1);
}
