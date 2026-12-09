class GateCheckResult {
  const GateCheckResult({
    required this.checkId,
    required this.gateId,
    required this.plateNormalized,
    required this.ocrConfidence,
    required this.registrationStatus,
    required this.faceMatchStatus,
    required this.overallStatus,
    required this.decisionReason,
    this.ownerName,
    this.vehicleType,
    this.vehicleModel,
    this.recommendation,
    this.reasonCode,
    this.faceSimilarity,
    this.matchThreshold,
  });

  factory GateCheckResult.fromJson(Map<String, dynamic> json) {
    return GateCheckResult(
      checkId: json['check_id'] as String,
      gateId: json['gate_id'] as String,
      plateNormalized: json['plate_normalized'] as String?,
      ocrConfidence: (json['ocr_confidence'] as num?)?.toDouble(),
      registrationStatus: json['registration_status'] as String,
      faceMatchStatus: json['face_match_status'] as String,
      overallStatus: json['overall_status'] as String,
      decisionReason: json['decision_reason'] as String,
      ownerName: json['owner_name'] as String?,
      vehicleType: json['vehicle_type'] as String?,
      vehicleModel: json['vehicle_model'] as String?,
      recommendation: json['recommendation'] as String?,
      reasonCode: json['reason_code'] as String?,
      faceSimilarity: (json['face_similarity'] as num?)?.toDouble(),
      matchThreshold: (json['match_threshold'] as num?)?.toDouble(),
    );
  }

  final String checkId;
  final String gateId;
  final String? plateNormalized;
  final double? ocrConfidence;
  final String registrationStatus;
  final String faceMatchStatus;
  final String overallStatus;
  final String decisionReason;
  final String? ownerName;
  final String? vehicleType;
  final String? vehicleModel;
  final String? recommendation;
  final String? reasonCode;
  final double? faceSimilarity;
  final double? matchThreshold;
}

class GateDecisionResult {
  const GateDecisionResult({
    required this.checkId,
    required this.decision,
    required this.reason,
  });

  factory GateDecisionResult.fromJson(Map<String, dynamic> json) {
    return GateDecisionResult(
      checkId: json['check_id'] as String,
      decision: json['manual_decision'] as String,
      reason: json['manual_decision_reason'] as String,
    );
  }

  final String checkId;
  final String decision;
  final String reason;
}
