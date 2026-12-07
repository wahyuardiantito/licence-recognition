import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PilotFaceTemplateStore {
  static const modelId = 'facenet_inceptionresnetv1_160_uint8';
  static const modelVersion =
      'sha256-2c2a5f007baf5015c23e2881ad0276f9974ad22a13859f4a642786ea73d2585f';
  static const embeddingDimension = 512;

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  String _key(String personId) => 'pilot_face_template_$personId';

  Future<void> save(String personId, List<double> embedding) async {
    if (embedding.length != embeddingDimension ||
        embedding.any((value) => !value.isFinite)) {
      throw ArgumentError.value(embedding.length, 'embedding', 'Invalid vector');
    }

    await _storage.write(
      key: _key(personId),
      value: jsonEncode({
        'model_id': modelId,
        'model_version': modelVersion,
        'embedding_dimension': embeddingDimension,
        'embedding': embedding,
      }),
    );
  }

  Future<List<double>?> read(String personId) async {
    final serialized = await _storage.read(key: _key(personId));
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

  Future<void> delete(String personId) => _storage.delete(key: _key(personId));

  static double cosineSimilarity(List<double> left, List<double> right) {
    if (left.length != embeddingDimension || right.length != embeddingDimension) {
      throw ArgumentError('Face embedding dimensions do not match');
    }

    var dot = 0.0;
    var leftNorm = 0.0;
    var rightNorm = 0.0;
    for (var index = 0; index < embeddingDimension; index++) {
      dot += left[index] * right[index];
      leftNorm += left[index] * left[index];
      rightNorm += right[index] * right[index];
    }

    final denominator = math.sqrt(leftNorm) * math.sqrt(rightNorm);
    if (denominator == 0) throw ArgumentError('Empty face embedding');
    return (dot / denominator).clamp(-1.0, 1.0);
  }
}
