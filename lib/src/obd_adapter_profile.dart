import 'obd_profile_validator.dart';

/// Version of the [AdapterProfile] JSON layout. Bump it when a field is
/// renamed, removed, or changes meaning. Adding an optional field does not
/// need a bump.
const int adapterProfileSchemaVersion = 1;

/// Version of this library, recorded in every profile.
const String obd2KitVersion = '0.2.0-dev';

/// One GATT characteristic and the properties the adapter advertises for it.
class GattCharacteristicInfo {
  const GattCharacteristicInfo({required this.uuid, required this.properties});

  final String uuid;

  /// Subset of: read, write, writeWithoutResponse, notify, indicate.
  final List<String> properties;

  Map<String, Object?> toJson() => {'uuid': uuid, 'properties': properties};

  factory GattCharacteristicInfo.fromJson(Map<String, Object?> json) =>
      GattCharacteristicInfo(
        uuid: json['uuid']! as String,
        properties: (json['properties']! as List<Object?>).cast<String>(),
      );
}

/// One GATT service and its characteristics.
class GattServiceInfo {
  const GattServiceInfo({required this.uuid, required this.characteristics});

  final String uuid;
  final List<GattCharacteristicInfo> characteristics;

  Map<String, Object?> toJson() => {
        'uuid': uuid,
        'characteristics': [for (final c in characteristics) c.toJson()],
      };

  factory GattServiceInfo.fromJson(Map<String, Object?> json) =>
      GattServiceInfo(
        uuid: json['uuid']! as String,
        characteristics: [
          for (final c in json['characteristics']! as List<Object?>)
            GattCharacteristicInfo.fromJson(
              (c! as Map<Object?, Object?>).cast<String, Object?>(),
            ),
        ],
      );
}

/// BLE layout of the adapter: what it advertised, the GATT table, and the
/// characteristics the library chose for the ELM327 serial link.
///
/// No device ID is stored. Android device IDs are the unit's Bluetooth
/// address, so only the advertised name is kept.
class BleLayout {
  const BleLayout({
    required this.platform,
    required this.advertisedName,
    required this.advertisedServices,
    required this.services,
    required this.writeCharacteristic,
    required this.notifyCharacteristic,
    required this.writeMode,
    required this.mtu,
  });

  /// Platform the profile was captured on, for example `android` or `iOS`.
  final String platform;

  /// Name from the advertisement or the platform. Null when none was given.
  final String? advertisedName;

  /// Service UUIDs from the advertisement.
  final List<String> advertisedServices;

  final List<GattServiceInfo> services;

  /// UUID of the characteristic the library writes commands to.
  final String writeCharacteristic;

  /// UUID of the characteristic the library reads replies from.
  final String notifyCharacteristic;

  /// `withResponse` or `withoutResponse`.
  final String writeMode;

  /// Negotiated MTU, when the platform reports it.
  final int? mtu;

  Map<String, Object?> toJson() => {
        'platform': platform,
        'advertisedName': advertisedName,
        'advertisedServices': advertisedServices,
        'services': [for (final s in services) s.toJson()],
        'writeCharacteristic': writeCharacteristic,
        'notifyCharacteristic': notifyCharacteristic,
        'writeMode': writeMode,
        'mtu': mtu,
      };

  factory BleLayout.fromJson(Map<String, Object?> json) => BleLayout(
        platform: json['platform']! as String,
        advertisedName: json['advertisedName'] as String?,
        advertisedServices:
            (json['advertisedServices']! as List<Object?>).cast<String>(),
        services: [
          for (final s in json['services']! as List<Object?>)
            GattServiceInfo.fromJson(
              (s! as Map<Object?, Object?>).cast<String, Object?>(),
            ),
        ],
        writeCharacteristic: json['writeCharacteristic']! as String,
        notifyCharacteristic: json['notifyCharacteristic']! as String,
        writeMode: json['writeMode']! as String,
        mtu: json['mtu'] as int?,
      );
}

/// The first `0100` request after the session opened. [outcome] is `data`
/// when the adapter returned supported-PID data (the bytes are not stored),
/// `timeout` when no prompt arrived, or the adapter's status text otherwise
/// (for example `SEARCHING... UNABLE TO CONNECT`).
class FirstRequest {
  const FirstRequest({required this.outcome, required this.elapsedMs});

  final String outcome;
  final int elapsedMs;

  Map<String, Object?> toJson() => {'outcome': outcome, 'elapsedMs': elapsedMs};

  factory FirstRequest.fromJson(Map<String, Object?> json) => FirstRequest(
        outcome: json['outcome']! as String,
        elapsedMs: json['elapsedMs']! as int,
      );
}

/// Description of one adapter: what it advertised, what it reports about
/// itself, and what it accepted. Describes the adapter only. It holds no VIN,
/// no PID values, and no device ID.
///
/// A field is null when its command was rejected (`?`, `NO DATA`), timed out,
/// or was not sent. One failing command does not stop the capture.
class AdapterProfile {
  const AdapterProfile({
    this.schemaVersion = adapterProfileSchemaVersion,
    this.libraryVersion = obd2KitVersion,
    this.ble,
    this.ati,
    this.atAt1,
    this.atrv,
    this.stdi,
    this.sti,
    this.setUp = const {},
    this.firstRequest,
  });

  final int schemaVersion;

  /// Version of obd2_kit that captured the profile.
  final String libraryVersion;

  /// BLE layout. Null when the profile was taken without a BLE link (tests).
  final BleLayout? ble;

  /// `ATI`: chip and firmware.
  final String? ati;

  /// `AT@1`: device description.
  final String? atAt1;

  /// `ATRV`: battery voltage.
  final String? atrv;

  /// `STDI`: STN device identifier. Only answered by STN chips.
  final String? stdi;

  /// `STI`: STN firmware version. Only answered by STN chips.
  final String? sti;

  /// Set-up commands the library ran, mapped to the adapter's reply. A null
  /// value means the command got no answer (timeout) or was not sent.
  final Map<String, String?> setUp;

  /// The first `0100` after the session opened, or null if none was sent.
  final FirstRequest? firstRequest;

  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'libraryVersion': libraryVersion,
        'ble': ble?.toJson(),
        'identity': {
          'ati': ati,
          'atAt1': atAt1,
          'atrv': atrv,
          'stdi': stdi,
          'sti': sti,
        },
        'setUp': setUp,
        'firstRequest': firstRequest?.toJson(),
      };

  factory AdapterProfile.fromJson(Map<String, Object?> json) {
    final version = json['schemaVersion'];
    if (version != adapterProfileSchemaVersion) {
      throw FormatException('Unsupported adapter profile schema: $version');
    }
    final identity = (json['identity']! as Map<Object?, Object?>)
        .cast<String, Object?>();
    final ble = json['ble'];
    final first = json['firstRequest'];
    return AdapterProfile(
      libraryVersion: json['libraryVersion']! as String,
      ble: ble == null
          ? null
          : BleLayout.fromJson((ble as Map<Object?, Object?>).cast()),
      ati: identity['ati'] as String?,
      atAt1: identity['atAt1'] as String?,
      atrv: identity['atrv'] as String?,
      stdi: identity['stdi'] as String?,
      sti: identity['sti'] as String?,
      setUp: ((json['setUp']! as Map<Object?, Object?>)
          .cast<String, String?>()),
      firstRequest: first == null
          ? null
          : FirstRequest.fromJson((first as Map<Object?, Object?>).cast()),
    );
  }

  /// Checks profile JSON before it is used or shared: size, syntax, schema
  /// version, field types, UUID shapes, and privacy (no VIN, no Bluetooth
  /// address, no device UUID). Never throws. Returns the profile when there
  /// are no errors, otherwise the problems, each with a field path.
  static ProfileCheck parse(String json) => checkAdapterProfileJson(json);

  /// Short plain-text form for pasting into an issue.
  String toText() {
    String show(String? v) => v ?? '(no answer)';
    final b = StringBuffer()
      ..writeln('OBD-II adapter profile')
      ..writeln('schema $schemaVersion, obd2_kit $libraryVersion')
      ..writeln();
    final layout = ble;
    if (layout != null) {
      b
        ..writeln('BLE (${layout.platform})')
        ..writeln('  name: ${layout.advertisedName ?? '(none advertised)'}')
        ..writeln(
          '  advertised services: '
          '${layout.advertisedServices.isEmpty ? '(none)' : layout.advertisedServices.join(', ')}',
        )
        ..writeln(
          '  write: ${layout.writeCharacteristic} (${layout.writeMode})',
        )
        ..writeln('  notify: ${layout.notifyCharacteristic}')
        ..writeln('  mtu: ${layout.mtu ?? '(unknown)'}');
      for (final s in layout.services) {
        b.writeln('  service ${s.uuid}');
        for (final c in s.characteristics) {
          b.writeln('    ${c.uuid}: ${c.properties.join(', ')}');
        }
      }
      b.writeln();
    }
    b
      ..writeln('Identity')
      ..writeln('  ATI: ${show(ati)}')
      ..writeln('  AT@1: ${show(atAt1)}')
      ..writeln('  ATRV: ${show(atrv)}');
    if (stdi != null || sti != null) {
      b
        ..writeln('  STDI: ${show(stdi)}')
        ..writeln('  STI: ${show(sti)}');
    }
    b.writeln();
    if (setUp.isNotEmpty) {
      b.writeln('Set-up');
      setUp.forEach((cmd, reply) => b.writeln('  $cmd: ${show(reply)}'));
      b.writeln();
    }
    final first = firstRequest;
    if (first != null) {
      b.writeln(
        'First 0100: ${first.outcome} (${first.elapsedMs} ms)',
      );
    }
    return b.toString().trimRight();
  }

  @override
  String toString() => toText();
}

/// Reply text cleaned for a profile: prompt removed, lines trimmed, empty
/// lines dropped, joined with a space. Null when there is no text.
String? cleanProfileReply(String raw) {
  final parts = raw
      .replaceAll('>', '')
      .split(RegExp(r'[\r\n]'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  return parts.isEmpty ? null : parts.join(' ');
}

/// Identity-style value from a reply: null when the adapter rejected the
/// command (`?`), reported `NO DATA`, or answered with an error.
String? identityValue(String raw) {
  final cleaned = cleanProfileReply(raw);
  if (cleaned == null) return null;
  if (cleaned == '?') return null;
  const rejected = ['NO DATA', 'UNABLE TO CONNECT', 'ERROR', 'STOPPED'];
  if (rejected.any(cleaned.contains)) return null;
  return cleaned;
}
