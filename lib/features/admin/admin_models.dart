class PersonRecord {
  const PersonRecord({
    required this.id,
    required this.campusReference,
    required this.displayName,
    required this.status,
  });

  factory PersonRecord.fromJson(Map<String, dynamic> json) {
    return PersonRecord(
      id: json['id'] as String,
      campusReference: json['campus_reference'] as String,
      displayName: json['display_name'] as String,
      status: json['status'] as String,
    );
  }

  final String id;
  final String campusReference;
  final String displayName;
  final String status;
}

class VehicleRecord {
  const VehicleRecord({
    required this.id,
    required this.plateNumber,
    required this.vehicleType,
    required this.registrationStatus,
  });

  factory VehicleRecord.fromJson(Map<String, dynamic> json) {
    return VehicleRecord(
      id: json['id'] as String,
      plateNumber: json['plate_normalized'] as String,
      vehicleType: json['vehicle_type'] as String?,
      registrationStatus: json['registration_status'] as String,
    );
  }

  final String id;
  final String plateNumber;
  final String? vehicleType;
  final String registrationStatus;
}

class AuthorizationRecord {
  const AuthorizationRecord({
    required this.id,
    required this.vehicleId,
    required this.personId,
    required this.authorizationType,
    required this.status,
  });

  factory AuthorizationRecord.fromJson(Map<String, dynamic> json) {
    return AuthorizationRecord(
      id: json['id'] as String,
      vehicleId: json['vehicle_id'] as String,
      personId: json['person_id'] as String,
      authorizationType: json['authorization_type'] as String,
      status: json['status'] as String,
    );
  }

  final String id;
  final String vehicleId;
  final String personId;
  final String authorizationType;
  final String status;
}
