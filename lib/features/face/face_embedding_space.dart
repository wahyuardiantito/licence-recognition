import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

/// Outcome of comparing a probe face embedding with an enrolled template.
enum FaceMatchOutcome { match, belowThreshold, degenerate }

class FaceMatchResult {
  const FaceMatchResult({required this.outcome, this.score});

  final FaceMatchOutcome outcome;

  /// Centered cosine similarity, or `null` when the vectors are degenerate.
  final double? score;

  bool get isMatch => outcome == FaceMatchOutcome.match;

  bool get isDegenerate => outcome == FaceMatchOutcome.degenerate;
}

/// Shared embedding space for the pilot FaceNet templates.
///
/// `assets/models/facenet.tflite` is a fully quantized uint8 model whose output
/// zero point is 0, so every negative component is clamped away. Roughly half
/// of the 512 output dimensions are always zero and the remaining values are
/// dominated by a direction shared by all faces, which makes raw cosine
/// similarity unusable (unrelated faces score around 0.90). Subtracting the
/// reference mean in [assetPath] removes that shared direction before the
/// cosine is computed.
class FaceEmbeddingSpace {
  FaceEmbeddingSpace({required List<double> mean}) : mean = List.unmodifiable(mean) {
    if (this.mean.length != dimension) {
      throw ArgumentError.value(
        this.mean.length,
        'mean',
        'Face embedding mean must have $dimension dimensions',
      );
    }
    if (this.mean.any((value) => !value.isFinite)) {
      throw const FormatException('Face embedding mean contains invalid values');
    }
  }

  static const String assetPath = 'assets/models/facenet_mean.json';
  static const int dimension = 512;

  /// Smallest acceptable norm of the raw embedding. Real FaceNet outputs have a
  /// norm around 42, so this only rejects empty or corrupt buffers (an all-zero
  /// vector has a large *centered* norm and would otherwise look usable).
  static const double minRawNorm = 5.0;

  /// Smallest acceptable norm after centering; a vector that collapses onto the
  /// mean carries no identity information, so its cosine is meaningless.
  static const double minCenteredNorm = 0.5;

  /// Smallest acceptable ratio between the centered and the raw norm, which
  /// rejects vectors that almost coincide with the mean direction.
  static const double minCenteredNormRatio = 0.02;

  final List<double> mean;

  static FaceEmbeddingSpace? _cached;
  static Future<FaceEmbeddingSpace>? _loading;

  /// Loads and caches the reference mean shipped with the application.
  static Future<FaceEmbeddingSpace> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final pending = _loading;
    if (pending != null) return pending;

    final future = rootBundle
        .loadString(assetPath)
        .then<FaceEmbeddingSpace>(fromAssetJson);
    _loading = future;
    try {
      final space = await future;
      _cached = space;
      return space;
    } finally {
      _loading = null;
    }
  }

  static FaceEmbeddingSpace fromAssetJson(String source) {
    final record = jsonDecode(source) as Map<String, dynamic>;
    if (record['embedding_dimension'] != dimension) {
      throw const FormatException('Unexpected face embedding dimension');
    }
    final centering = record['centering'];
    if (centering != null && centering != 'subtract_raw_mean') {
      throw const FormatException('Unsupported face embedding centering');
    }
    final values = record['mean'];
    if (values is! List || values.length != dimension) {
      throw const FormatException('Invalid face embedding mean');
    }
    return FaceEmbeddingSpace(
      mean: [
        for (final value in values)
          if (value is num && value.toDouble().isFinite)
            value.toDouble()
          else
            throw const FormatException('Invalid face embedding mean value'),
      ],
    );
  }

  /// True when [embedding] carries usable identity information in this space.
  bool isUsable(List<double> embedding) {
    if (embedding.length != dimension) return false;
    var centered = 0.0;
    var raw = 0.0;
    for (var index = 0; index < dimension; index++) {
      final value = embedding[index];
      if (!value.isFinite) return false;
      final difference = value - mean[index];
      centered += difference * difference;
      raw += value * value;
    }
    return _isUsable(centered, raw);
  }

  /// Compares two embeddings in the centered space.
  FaceMatchResult compare(
    List<double> probe,
    List<double> template, {
    required double threshold,
  }) {
    if (probe.length != dimension || template.length != dimension) {
      throw ArgumentError('Face embedding dimensions do not match');
    }

    var dot = 0.0;
    var probeCentered = 0.0;
    var templateCentered = 0.0;
    var probeRaw = 0.0;
    var templateRaw = 0.0;
    for (var index = 0; index < dimension; index++) {
      final probeValue = probe[index];
      final templateValue = template[index];
      if (!probeValue.isFinite || !templateValue.isFinite) {
        return const FaceMatchResult(outcome: FaceMatchOutcome.degenerate);
      }
      final probeDifference = probeValue - mean[index];
      final templateDifference = templateValue - mean[index];
      dot += probeDifference * templateDifference;
      probeCentered += probeDifference * probeDifference;
      templateCentered += templateDifference * templateDifference;
      probeRaw += probeValue * probeValue;
      templateRaw += templateValue * templateValue;
    }

    if (!_isUsable(probeCentered, probeRaw) ||
        !_isUsable(templateCentered, templateRaw)) {
      return const FaceMatchResult(outcome: FaceMatchOutcome.degenerate);
    }

    final score =
        (dot / math.sqrt(probeCentered * templateCentered)).clamp(-1.0, 1.0);
    return FaceMatchResult(
      outcome: score >= threshold
          ? FaceMatchOutcome.match
          : FaceMatchOutcome.belowThreshold,
      score: score,
    );
  }

  static bool _isUsable(double centeredSquared, double rawSquared) {
    if (!centeredSquared.isFinite || !rawSquared.isFinite) return false;
    final rawNorm = math.sqrt(rawSquared);
    if (rawNorm < minRawNorm) return false;
    final centeredNorm = math.sqrt(centeredSquared);
    if (centeredNorm < minCenteredNorm) return false;
    return centeredNorm >= minCenteredNormRatio * rawNorm;
  }
}
