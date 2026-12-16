import 'dart:convert';

import 'package:http/http.dart' as http;

/// Decodes a VIN into year/make/model/trim via NHTSA's public vPIC API.
/// Returns null if the VIN can't be decoded (invalid, network failure, or
/// missing make/model).
Future<({int year, String make, String model, String? trim})?> decodeVin(
    String vin) async {
  final uri =
      Uri.parse('https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValues/$vin?format=json');
  final response = await http.get(uri).timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) return null;

  final data = jsonDecode(response.body) as Map<String, dynamic>;
  final results = data['Results'] as List<dynamic>?;
  if (results == null || results.isEmpty) return null;
  final result = results.first as Map<String, dynamic>;

  final make = (result['Make'] as String?)?.trim() ?? '';
  final model = (result['Model'] as String?)?.trim() ?? '';
  final year = int.tryParse((result['ModelYear'] as String?)?.trim() ?? '');
  final trim = (result['Trim'] as String?)?.trim();

  if (make.isEmpty || model.isEmpty || year == null) return null;
  return (year: year, make: make, model: model, trim: (trim?.isEmpty ?? true) ? null : trim);
}
