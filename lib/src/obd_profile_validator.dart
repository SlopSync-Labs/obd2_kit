import 'dart:convert';

import 'obd_adapter_profile.dart';

/// Largest profile accepted, in UTF-8 bytes.
const int maxProfileBytes = 64 * 1024;

/// One problem found in a profile. [path] names the field, for example
/// `ble.services[2].characteristics[0].uuid`. [message] never repeats the
/// flagged value, so a report can be pasted without leaking it.
class ProfileProblem {
  const ProfileProblem(this.path, this.message);

  final String path;
  final String message;

  @override
  String toString() => '$path: $message';
}

/// Result of checking profile JSON. [profile] is set only when [errors] is
/// empty. [notes] lists unknown fields, which a newer minor version may add;
/// they do not make a profile invalid.
class ProfileCheck {
  const ProfileCheck({
    this.profile,
    this.errors = const [],
    this.notes = const [],
  });

  final AdapterProfile? profile;
  final List<ProfileProblem> errors;
  final List<ProfileProblem> notes;

  /// True when the profile parsed and has no errors.
  bool get ok => profile != null && errors.isEmpty;
}

/// Path used for problems that are about the whole file, not one field.
const _fileLevel = '(file)';

const _rootKeys = {
  'schemaVersion',
  'libraryVersion',
  'ble',
  'identity',
  'setUp',
  'firstRequest',
};
const _bleKeys = {
  'platform',
  'advertisedName',
  'advertisedServices',
  'services',
  'writeCharacteristic',
  'notifyCharacteristic',
  'writeMode',
  'mtu',
};
const _serviceKeys = {'uuid', 'characteristics'};
const _characteristicKeys = {'uuid', 'properties'};
const _identityKeys = {'ati', 'atAt1', 'atrv', 'stdi', 'sti'};
const _firstRequestKeys = {'outcome', 'elapsedMs'};

/// Property names the library writes. Others are kept as notes, since a
/// newer platform may report more.
const _knownProperties = {
  'read',
  'write',
  'writeWithoutResponse',
  'notify',
  'indicate',
};
const _writeModes = {'withResponse', 'withoutResponse'};

// A VIN is 17 characters with no I, O or Q. The check has no word-boundary
// guards on purpose: a VIN glued to other text must still be caught.
final _vinPattern = RegExp(r'[A-HJ-NPR-Z0-9]{17}');
final _macPattern = RegExp(r'(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}');
final _fullUuidPattern = RegExp(
  r'[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}',
);
// 16-bit, 32-bit, or full 128-bit UUID text.
final _uuidShape = RegExp(
  r'^(?:[0-9A-Fa-f]{4}|[0-9A-Fa-f]{8}|'
  r'[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})$',
);
// Fields that hold GATT UUIDs. Vendor UUIDs are legitimately not Bluetooth
// base UUIDs, so these fields are not scanned for UUIDs. Any other UUID
// (such as an iOS device ID) is flagged.
final _gattUuidPath = RegExp(
  r'^ble\.(?:advertisedServices\[\d+\]|services\[\d+\]\.uuid|'
  r'services\[\d+\]\.characteristics\[\d+\]\.uuid|'
  r'writeCharacteristic|notifyCharacteristic)$',
);

/// Checks profile JSON text: size, syntax, schema version, field types,
/// UUID shapes, and privacy (no VIN, no Bluetooth address, no device UUID).
/// Never throws.
ProfileCheck checkAdapterProfileJson(String text) {
  final size = utf8.encode(text).length;
  if (size > maxProfileBytes) {
    return ProfileCheck(
      errors: [
        ProfileProblem(
          _fileLevel,
          'the file is $size bytes; the limit is $maxProfileBytes',
        ),
      ],
    );
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (e) {
    final at = e.offset == null ? '' : ' (character ${e.offset})';
    return ProfileCheck(
      errors: [ProfileProblem(_fileLevel, 'not valid JSON: ${e.message}$at')],
    );
  }
  if (decoded is! Map) {
    return ProfileCheck(
      errors: [
        ProfileProblem(
          _fileLevel,
          'expected a JSON object at the top level, got ${_kind(decoded)}',
        ),
      ],
    );
  }

  final root = decoded.cast<String, Object?>();
  final w = _Walk();
  _checkSchemaVersion(root, w);
  if (w.errors.isNotEmpty) {
    // Other checks assume the layout of this schema version.
    return ProfileCheck(errors: w.errors);
  }

  _checkRoot(root, w);
  w.scan(root, '');

  AdapterProfile? profile;
  if (w.errors.isEmpty) {
    try {
      profile = AdapterProfile.fromJson(root);
    } on Object catch (e) {
      w.error(_fileLevel, 'could not build the profile (${e.runtimeType})');
    }
  }
  return ProfileCheck(profile: profile, errors: w.errors, notes: w.notes);
}

bool _isString(Object? v) => v is String;
bool _isInt(Object? v) => v is int;
bool _isObject(Object? v) => v is Map;
bool _isList(Object? v) => v is List;

/// Name of the JSON kind of [v], for messages. Never the value itself.
String _kind(Object? v) => switch (v) {
      null => 'null',
      String() => 'text',
      bool() => 'true or false',
      num() => 'a number',
      List() => 'a list',
      Map() => 'an object',
      _ => 'an unknown value',
    };

String _join(String parent, String key) =>
    parent.isEmpty ? key : '$parent.$key';

/// Privacy hit for [text], or null. The text is not included in the result.
String? _privacyHit(String text, {required bool gattUuid}) {
  if (_vinPattern.hasMatch(text)) return 'looks like a VIN';
  if (_macPattern.hasMatch(text)) return 'looks like a Bluetooth address';
  if (!gattUuid && _fullUuidPattern.hasMatch(text)) {
    return 'looks like a device UUID (not a GATT UUID)';
  }
  return null;
}

void _checkSchemaVersion(Map<String, Object?> root, _Walk w) {
  if (!w.field(root, 'schemaVersion', '', _isInt, 'a whole number')) return;
  final version = root['schemaVersion'];
  if (version != adapterProfileSchemaVersion) {
    w.error(
      'schemaVersion',
      'unsupported schema version $version; this library reads version '
          '$adapterProfileSchemaVersion',
    );
  }
}

void _checkRoot(Map<String, Object?> root, _Walk w) {
  w.unknown(root, '', _rootKeys);
  w.field(root, 'libraryVersion', '', _isString, 'text');

  final ble = w.objectField(root, 'ble', '', nullable: true);
  if (ble != null) _checkBle(ble, 'ble', w);

  final identity = w.objectField(root, 'identity', '');
  if (identity != null) {
    w.unknown(identity, 'identity', _identityKeys);
    for (final key in _identityKeys) {
      w.field(identity, key, 'identity', _isString, 'text', nullable: true);
    }
  }

  final setUp = w.objectField(root, 'setUp', '');
  if (setUp != null) {
    setUp.forEach((command, reply) {
      w.value(
        reply,
        _join('setUp', command),
        _isString,
        'text',
        nullable: true,
      );
    });
  }

  final first = w.objectField(root, 'firstRequest', '', nullable: true);
  if (first != null) {
    w.unknown(first, 'firstRequest', _firstRequestKeys);
    w.field(first, 'outcome', 'firstRequest', _isString, 'text');
    w.field(first, 'elapsedMs', 'firstRequest', _isInt, 'a whole number');
  }
}

void _checkBle(Map<String, Object?> ble, String path, _Walk w) {
  w.unknown(ble, path, _bleKeys);
  w.field(ble, 'platform', path, _isString, 'text');
  w.field(ble, 'advertisedName', path, _isString, 'text', nullable: true);

  final advertised = w.listField(ble, 'advertisedServices', path);
  if (advertised != null) {
    for (var i = 0; i < advertised.length; i++) {
      w.uuid(advertised[i], '$path.advertisedServices[$i]');
    }
  }

  final services = w.listField(ble, 'services', path);
  if (services != null) {
    for (var i = 0; i < services.length; i++) {
      final sp = '$path.services[$i]';
      final service = w.asObject(services[i], sp);
      if (service == null) continue;
      w.unknown(service, sp, _serviceKeys);
      w.uuidField(service, 'uuid', sp);

      final chars = w.listField(service, 'characteristics', sp);
      if (chars == null) continue;
      for (var j = 0; j < chars.length; j++) {
        final cp = '$sp.characteristics[$j]';
        final c = w.asObject(chars[j], cp);
        if (c == null) continue;
        w.unknown(c, cp, _characteristicKeys);
        w.uuidField(c, 'uuid', cp);

        final props = w.listField(c, 'properties', cp);
        if (props == null) continue;
        for (var k = 0; k < props.length; k++) {
          final pp = '$cp.properties[$k]';
          if (!w.value(props[k], pp, _isString, 'text')) continue;
          if (!_knownProperties.contains(props[k])) {
            w.note(pp, 'property not known to this library; kept as a note');
          }
        }
      }
    }
  }

  w.uuidField(ble, 'writeCharacteristic', path);
  w.uuidField(ble, 'notifyCharacteristic', path);

  if (w.field(ble, 'writeMode', path, _isString, 'text') &&
      !_writeModes.contains(ble['writeMode'])) {
    w.error(
      _join(path, 'writeMode'),
      'expected withResponse or withoutResponse',
    );
  }
  w.field(ble, 'mtu', path, _isInt, 'a whole number', nullable: true);
}

/// Collects errors and notes while walking the decoded JSON.
class _Walk {
  final List<ProfileProblem> errors = [];
  final List<ProfileProblem> notes = [];

  void error(String path, String message) =>
      errors.add(ProfileProblem(path, message));

  void note(String path, String message) =>
      notes.add(ProfileProblem(path, message));

  /// Checks one value. A null is accepted only when [nullable] is true.
  bool value(
    Object? v,
    String path,
    bool Function(Object?) isType,
    String want, {
    bool nullable = false,
  }) {
    if (v == null && nullable) return true;
    if (isType(v)) return true;
    error(
      path,
      'expected $want${nullable ? ' or null' : ''}, got ${_kind(v)}',
    );
    return false;
  }

  /// Checks a field of [m]. A missing key is an error.
  bool field(
    Map<String, Object?> m,
    String key,
    String parent,
    bool Function(Object?) isType,
    String want, {
    bool nullable = false,
  }) {
    final path = _join(parent, key);
    if (!m.containsKey(key)) {
      error(path, 'missing');
      return false;
    }
    return value(m[key], path, isType, want, nullable: nullable);
  }

  Map<String, Object?>? objectField(
    Map<String, Object?> m,
    String key,
    String parent, {
    bool nullable = false,
  }) {
    if (!field(m, key, parent, _isObject, 'an object', nullable: nullable)) {
      return null;
    }
    final v = m[key];
    return v is Map ? v.cast<String, Object?>() : null;
  }

  List<Object?>? listField(
    Map<String, Object?> m,
    String key,
    String parent,
  ) {
    if (!field(m, key, parent, _isList, 'a list')) return null;
    final v = m[key];
    return v is List ? v : null;
  }

  Map<String, Object?>? asObject(Object? v, String path) {
    if (!value(v, path, _isObject, 'an object')) return null;
    return (v! as Map).cast<String, Object?>();
  }

  /// Checks a UUID value: text in 16-bit, 32-bit, or 128-bit form.
  void uuid(Object? v, String path) {
    if (!value(v, path, _isString, 'a UUID as text')) return;
    if (v is String && !_uuidShape.hasMatch(v)) {
      error(path, 'not a UUID (16-bit, 32-bit or 128-bit form expected)');
    }
  }

  void uuidField(Map<String, Object?> m, String key, String parent) {
    final path = _join(parent, key);
    if (!m.containsKey(key)) {
      error(path, 'missing');
      return;
    }
    uuid(m[key], path);
  }

  /// Reports unknown fields as notes. A name that trips a privacy check is
  /// skipped here, since the privacy scan reports it as an error.
  void unknown(Map<String, Object?> m, String parent, Set<String> known) {
    for (final key in m.keys) {
      if (known.contains(key)) continue;
      if (_privacyHit(key, gattUuid: false) != null) continue;
      note(
        _join(parent, key),
        'unknown field, kept as a note: a newer version may add it',
      );
    }
  }

  /// Privacy scan over every field name and every string in the tree.
  void scan(Object? node, String path) {
    if (node is Map) {
      node.forEach((key, child) {
        final name = key.toString();
        final hit = _privacyHit(name, gattUuid: false);
        if (hit != null) {
          error(
            path.isEmpty ? _fileLevel : path,
            'a field name $hit; a profile must not carry it',
          );
        }
        scan(child, _join(path, name));
      });
    } else if (node is List) {
      for (var i = 0; i < node.length; i++) {
        scan(node[i], '$path[$i]');
      }
    } else if (node is String) {
      final hit = _privacyHit(node, gattUuid: _gattUuidPath.hasMatch(path));
      if (hit != null) {
        error(path, 'a value $hit; a profile must not carry it');
      }
    }
  }
}
