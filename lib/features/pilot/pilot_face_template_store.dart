import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PilotFaceTemplateStore {
  static const modelId = 'facenet_inceptionresnetv1_160_uint8';
  static const modelVersion =
      'sha256-2c2a5f007baf5015c23e2881ad0276f9974ad22a13859f4a642786ea73d2585f';
  static const embeddingDimension = 512;

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  String _key(String recordId) => 'pilot_face_template_$recordId';

  Future<void> save(String recordId, List<double> embedding) async {
    if (embedding.length != embeddingDimension ||
        embedding.any((value) => !value.isFinite)) {
      throw ArgumentError.value(embedding.length, 'embedding', 'Invalid vector');
    }

    await _storage.write(
      key: _key(recordId),
      value: jsonEncode({
        'model_id': modelId,
        'model_version': modelVersion,
        'embedding_dimension': embeddingDimension,
        'embedding': embedding,
      }),
    );
  }

  Future<List<double>?> read(String recordId) async {
    final serialized = await _storage.read(key: _key(recordId));
    if (serialized == null) return null;

    try {
      final record = jsonDecode(serialized) as Map<String, dynamic>;
      if (record['model_id'] != modelId ||
          record['model_version'] != modelVersion ||
          record['embedding_dimension'] != embeddingDimension) {
        return null;
      }
      final values = record['embedding'] as List<dynamic>;
      if (values.length != embeddingDimension ||
          values.any((value) => value is! num || !value.toDouble().isFinite)) {
        return null;
      }
      return values.map((value) => (value as num).toDouble()).toList();
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> delete(String recordId) => _storage.delete(key: _key(recordId));

  Future<void> migrateLegacyOwnerTemplate({
    required String legacyOwnerId,
    required List<String> vehicleIds,
  }) async {
    if (vehicleIds.isEmpty) return;

    final embedding = await read(legacyOwnerId);
    if (embedding == null) return;

    for (final vehicleId in vehicleIds) {
      if (await read(vehicleId) == null) {
        await save(vehicleId, embedding);
      }
    }
    if (!vehicleIds.contains(legacyOwnerId)) {
      await delete(legacyOwnerId);
    }
  }

  static double centeredCosineSimilarity(
    List<double> left,
    List<double> right,
  ) {
    if (left.length != embeddingDimension ||
        right.length != embeddingDimension) {
      throw ArgumentError('Face embedding dimensions do not match');
    }

    var leftMean = 0.0;
    var rightMean = 0.0;
    for (var index = 0; index < embeddingDimension; index++) {
      leftMean += left[index];
      rightMean += right[index];
    }
    leftMean /= embeddingDimension;
    rightMean /= embeddingDimension;

    var dot = 0.0;
    var leftNorm = 0.0;
    var rightNorm = 0.0;
    for (var index = 0; index < embeddingDimension; index++) {
      final centeredLeft = left[index] - leftMean;
      final centeredRight = right[index] - rightMean;
      dot += centeredLeft * centeredRight;
      leftNorm += centeredLeft * centeredLeft;
      rightNorm += centeredRight * centeredRight;
    }

    final denominator = math.sqrt(leftNorm) * math.sqrt(rightNorm);
    if (denominator == 0) {
      throw ArgumentError('Face embedding has no feature variation');
    }
    return (dot / denominator).clamp(-1.0, 1.0);
  }
}
