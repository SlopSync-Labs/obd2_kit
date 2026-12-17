import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Opt-in online VIN decode through NHTSA's public vPIC API.
///
/// Nothing in the library calls this on its own. The request carries the VIN
/// and nothing else from the caller: no cookies, a generic User-Agent, and a
/// 10 second timeout.
const String _vpicBase = 'https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValues/';
const Duration _vinDecodeTimeout = Duration(seconds: 10);

final RegExp _lookupVin = RegExp(r'^[A-HJ-NPR-Z0-9]{17}$');

/// True only for a 17-character VIN with no I, O or Q. Case is significant:
/// lowercase and padded values are rejected, not normalised.
bool isLookupVin(String vin) => _lookupVin.hasMatch(vin);

/// Vehicle details from NHTSA vPIC. A field is null when vPIC left it empty.
class VinDecode {
  const VinDecode({
    this.make,
    this.model,
    this.modelYear,
    this.trim,
    this.bodyClass,
    this.engineModel,
    this.displacementL,
    this.engineCylinders,
    this.fuelTypePrimary,
    this.plantCountry,
  });

  final String? make;
  final String? model;
  final String? modelYear;
  final String? trim;
  final String? bodyClass;
  final String? engineModel;
  final String? displacementL;
  final String? engineCylinders;
  final String? fuelTypePrimary;
  final String? plantCountry;
}

/// Thrown when the online decode fails. [message] is short and never contains
/// the raw response body.
class VinDecodeException implements Exception {
  const VinDecodeException(this.message);

  final String message;

  @override
  String toString() => 'VinDecodeException: $message';
}

/// Performs the GET and returns the HTTP status and body. Injected in tests.
typedef VinFetch = Future<({int status, String body})> Function(Uri url);

/// Decodes [vin] through NHTSA vPIC.
///
/// Throws [ArgumentError] for a malformed VIN before any request is made.
/// Throws [VinDecodeException] when the network fails, the reply is not a
/// usable vPIC result, or vPIC cannot decode the VIN.
Future<VinDecode> decodeVinOnline(String vin, {VinFetch? fetch}) async {
  if (!isLookupVin(vin)) {
    throw ArgumentError.value(vin, 'vin', 'not a 17-character VIN (no I, O or Q)');
  }
  final url = Uri.parse('$_vpicBase$vin?format=json');
  final get = fetch ?? _defaultFetch;

  final ({int status, String body}) reply;
  try {
    reply = await get(url).timeout(_vinDecodeTimeout);
  } on VinDecodeException {
    rethrow;
  } on TimeoutException {
    throw const VinDecodeException('NHTSA did not answer in time');
  } on SocketException {
    throw const VinDecodeException('no network connection to NHTSA');
  } on HandshakeException {
    throw const VinDecodeException('secure connection to NHTSA failed');
  } on HttpException {
    throw const VinDecodeException('NHTSA request failed');
  }

  if (reply.status != 200) {
    throw VinDecodeException('NHTSA returned HTTP ${reply.status}');
  }

  final Object? data;
  try {
    data = jsonDecode(reply.body);
  } on FormatException {
    throw const VinDecodeException('NHTSA reply was not valid JSON');
  }
  if (data is! Map<String, dynamic>) {
    throw const VinDecodeException('NHTSA reply had an unexpected shape');
  }
  final results = data['Results'];
  if (results is! List || results.isEmpty || results.first is! Map<String, dynamic>) {
    throw const VinDecodeException('NHTSA reply had no results');
  }
  final result = results.first as Map<String, dynamic>;

  final make = _clean(result['Make']);
  final model = _clean(result['Model']);
  final errorCode = _clean(result['ErrorCode']) ?? '0';
  if (errorCode != '0' && make == null && model == null) {
    throw const VinDecodeException('could not decode this VIN');
  }

  return VinDecode(
    make: make,
    model: model,
    modelYear: _clean(result['ModelYear']),
    trim: _clean(result['Trim']),
    bodyClass: _clean(result['BodyClass']),
    engineModel: _clean(result['EngineModel']),
    displacementL: _clean(result['DisplacementL']),
    engineCylinders: _clean(result['EngineCylinders']),
    fuelTypePrimary: _clean(result['FuelTypePrimary']),
    plantCountry: _clean(result['PlantCountry']),
  );
}

String? _clean(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Future<({int status, String body})> _defaultFetch(Uri url) async {
  final client = HttpClient()
    ..userAgent = 'obd2_kit'
    ..connectionTimeout = _vinDecodeTimeout;
  try {
    final request = await client.getUrl(url);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    return (status: response.statusCode, body: body);
  } finally {
    client.close(force: true);
  }
}
