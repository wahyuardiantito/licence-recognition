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
    this.vehicleModel,
    this.ownerId,
    this.ownerName,
  });

  factory VehicleRecord.fromJson(Map<String, dynamic> json) {
    return VehicleRecord(
      id: json['id'] as String,
      plateNumber: json['plate_normalized'] as String,
      vehicleType: json['vehicle_type'] as String?,
      vehicleModel: json['vehicle_model'] as String?,
      registrationStatus: json['registration_status'] as String,
      ownerId: json['owner_id'] as String?,
      ownerName: json['owner_name'] as String?,
    );
  }

  final String id;
  final String plateNumber;
  final String? vehicleType;
  final String? vehicleModel;
  final String registrationStatus;
  final String? ownerId;
  final String? ownerName;
}

/// One owner together with every vehicle they own, as returned by the
/// registration endpoints (`{"person": {...}, "vehicles": [...]}`).
class PersonDetail {
  const PersonDetail({required this.person, required this.vehicles});

  factory PersonDetail.fromJson(Map<String, dynamic> json) {
    return PersonDetail(
      person: PersonRecord.fromJson(json['person'] as Map<String, dynamic>),
      vehicles: (json['vehicles'] as List<dynamic>? ?? const [])
          .map((item) => VehicleRecord.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }

  final PersonRecord person;
  final List<VehicleRecord> vehicles;
}

class OperatorRecord {
  const OperatorRecord({
    required this.id,
    required this.username,
    required this.displayName,
    required this.isActive,
  });

  factory OperatorRecord.fromJson(Map<String, dynamic> json) {
    return OperatorRecord(
      id: json['id'] as String,
      username: json['username'] as String,
      displayName: json['display_name'] as String,
      isActive: (json['is_active'] as int? ?? 0) == 1,
    );
  }

  final String id;
  final String username;
  final String displayName;
  final bool isActive;
}

class FaceTemplateRecord {
  const FaceTemplateRecord({
    required this.id,
    required this.modelVersion,
    required this.preprocessingVersion,
    required this.isActive,
    this.createdAt,
  });

  factory FaceTemplateRecord.fromJson(Map<String, dynamic> json) {
    return FaceTemplateRecord(
      id: json['id'] as String,
      modelVersion: json['model_version'] as String,
      preprocessingVersion: json['preprocessing_version'] as String,
      isActive: json['is_active'] as bool? ?? false,
      createdAt: json['created_at'] as String?,
    );
  }

  final String id;
  final String modelVersion;
  final String preprocessingVersion;
  final bool isActive;
  final String? createdAt;
}

class StatsSummary {
  const StatsSummary({
    required this.persons,
    required this.vehicles,
    required this.operators,
    required this.templates,
    required this.checks,
  });

  factory StatsSummary.fromJson(Map<String, dynamic> json) {
    return StatsSummary(
      persons: json['persons'] as int? ?? 0,
      vehicles: json['vehicles'] as int? ?? 0,
      operators: json['operators'] as int? ?? 0,
      templates: json['templates'] as int? ?? 0,
      checks: json['checks'] as int? ?? 0,
    );
  }

  final int persons;
  final int vehicles;
  final int operators;
  final int templates;
  final int checks;
}

class CheckRecord {
  const CheckRecord({
    required this.id,
    required this.plateNormalized,
    required this.recommendation,
    required this.reasonCode,
    required this.registrationStatus,
    required this.faceStatus,
    required this.createdAt,
    this.ownerName,
    this.operatorName,
    this.decision,
    this.faceSimilarity,
  });

  factory CheckRecord.fromJson(Map<String, dynamic> json) {
    return CheckRecord(
      id: json['id'] as String,
      plateNormalized: json['plate_normalized'] as String? ?? '-',
      recommendation: json['recommendation'] as String? ?? '-',
      reasonCode: json['reason_code'] as String? ?? '-',
      registrationStatus: json['registration_status'] as String? ?? '-',
      faceStatus: json['face_status'] as String? ?? '-',
      createdAt: json['created_at'] as String? ?? '',
      ownerName: json['owner_name'] as String?,
      operatorName: (json['operator'] ?? json['operator_name']) as String?,
      decision: json['decision'] as String?,
      faceSimilarity: (json['face_similarity'] as num?)?.toDouble(),
    );
  }

  final String id;
  final String plateNormalized;
  final String recommendation;
  final String reasonCode;
  final String registrationStatus;
  final String faceStatus;
  final String createdAt;
  final String? ownerName;
  final String? operatorName;
  final String? decision;
  final double? faceSimilarity;
}

class AuditRecord {
  const AuditRecord({
    required this.id,
    required this.actorUsername,
    required this.action,
    required this.entityType,
    required this.metadata,
    required this.createdAt,
    this.entityId,
  });

  factory AuditRecord.fromJson(Map<String, dynamic> json) {
    return AuditRecord(
      id: json['id'] as String,
      actorUsername: json['actor_username'] as String? ?? '-',
      action: json['action'] as String? ?? '-',
      entityType: json['entity_type'] as String? ?? '-',
      entityId: json['entity_id'] as String?,
      metadata: json['metadata'] as String? ?? '{}',
      createdAt: json['created_at'] as String? ?? '',
    );
  }

  final String id;
  final String actorUsername;
  final String action;
  final String entityType;
  final String? entityId;
  final String metadata;
  final String createdAt;
}