import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PilotFaceTemplateStore {
  static const modelId = 'facenet_inceptionresnetv1_160_uint8';

  // "+mc1": templates are scored in the mean-centered space described by
  // [FaceEmbeddingSpace] (assets/models/facenet_mean.json). Templates written by
  // the previous raw-cosine build are rejected and must be enrolled again.
  static const modelVersion =
      'sha256-2c2a5f007baf5015c23e2881ad0276f9974ad22a13859f4a642786ea73d2585f+mc1';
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
}
