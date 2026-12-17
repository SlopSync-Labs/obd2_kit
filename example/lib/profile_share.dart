import 'dart:convert';

import 'package:obd2_kit/obd2_kit.dart';

/// The profile as JSON, indented so it reads well and pastes cleanly. This is
/// the form stored in `adapter_profiles/` and the form the Copy button uses.
String profileJsonText(AdapterProfile profile) =>
    const JsonEncoder.withIndent('  ').convert(profile.toJson());

/// Checks the exact JSON that would be copied, so the copied text is the text
/// that was checked. Errors mean a VIN, a Bluetooth address, or a device UUID
/// (or a schema problem) is in the profile.
ProfileCheck checkForSharing(AdapterProfile profile) =>
    AdapterProfile.parse(profileJsonText(profile));
