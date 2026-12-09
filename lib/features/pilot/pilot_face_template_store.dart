import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PilotFaceTemplateStore {
  static const modelId = 'facenet512_inceptionresnetv1_160_float_io';
  static const modelVersion =
      'sha256-4ff97d406893bc4aae2d922c28287045d58fa9fbcbfeb731b975fd2debbf1a80';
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
}
