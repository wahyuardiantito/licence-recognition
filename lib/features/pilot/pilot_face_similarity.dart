import 'dart:math' as math;

/// Metric helpers for comparing FaceNet embeddings.
///
/// FaceNet-512 produces signed, L2-normalizable vectors, so plain cosine
/// similarity is the correct metric. Both inputs are re-normalized here to keep
/// the score stable even if a caller passes an unnormalized vector.
class PilotFaceSimilarity {
  const PilotFaceSimilarity._();

  static double cosine(List<double> a, List<double> b) {
    if (a.isEmpty || a.length != b.length) {
      throw ArgumentError('Embedding dimensions must match and be non-empty');
    }

    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < a.length; i++) {
      final valueA = a[i];
      final valueB = b[i];
      dot += valueA * valueB;
      normA += valueA * valueA;
      normB += valueB * valueB;
    }

    if (normA <= 0 || normB <= 0) return 0;
    final similarity = dot / (math.sqrt(normA) * math.sqrt(normB));
    if (!similarity.isFinite) return 0;
    return similarity.clamp(-1.0, 1.0).toDouble();
  }
}
