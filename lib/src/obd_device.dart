import 'dart:convert';

class ObdDevice {
  final String id;
  final String platformName;
  final String? customName;

  ObdDevice({
    required this.id,
    required this.platformName,
    this.customName,
  });

  String get displayName =>
      (customName != null && customName!.isNotEmpty) ? customName! : platformName;

  ObdDevice copyWith({String? customName}) {
    return ObdDevice(
      id: id,
      platformName: platformName,
      customName: customName ?? this.customName,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'platformName': platformName,
      'customName': customName,
    };
  }

  factory ObdDevice.fromMap(Map<String, dynamic> map) {
    return ObdDevice(
      id: map['id'] as String,
      platformName: map['platformName'] as String,
      customName: map['customName'] as String?,
    );
  }

  String toJson() => jsonEncode(toMap());

  factory ObdDevice.fromJson(String json) =>
      ObdDevice.fromMap(jsonDecode(json) as Map<String, dynamic>);
}
