import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:platrecognition/features/face/face_embedding_space.dart';

/// Regression tests for the pilot face matching threshold.
///
/// The fixtures hold embeddings produced by `assets/models/facenet.tflite`
/// through the same preprocessing the app uses, so a change to the model,
/// the quantization handling, the reference mean, or the similarity math shows
/// up here.
void main() {
  const threshold = 0.60;

  late FaceEmbeddingSpace space;
  late Map<String, List<double>> vectors;

  setUpAll(() {
    space = FaceEmbeddingSpace.fromAssetJson(
      File('assets/models/facenet_mean.json').readAsStringSync(),
    );
    final fixture =
        jsonDecode(File('test/fixtures/face_embeddings.json').readAsStringSync())
            as Map<String, dynamic>;
    final raw = fixture['vectors'] as Map<String, dynamic>;
    vectors = {
      for (final entry in raw.entries)
        entry.key: [
          for (final value in entry.value as List<dynamic>)
            (value as num).toDouble(),
        ],
    };
  });

  double rawCosine(List<double> left, List<double> right) {
    var dot = 0.0;
    var leftNorm = 0.0;
    var rightNorm = 0.0;
    for (var index = 0; index < left.length; index++) {
      dot += left[index] * right[index];
      leftNorm += left[index] * left[index];
      rightNorm += right[index] * right[index];
    }
    return dot / (math.sqrt(leftNorm) * math.sqrt(rightNorm));
  }

  test('the reported impostor pair scores 0.907 with raw cosine', () {
    expect(
      rawCosine(vectors['prabowo_2']!, vectors['trump_0']!),
      closeTo(0.907, 0.002),
    );
  });

  test('the raw score of that impostor pair passes any old threshold', () {
    expect(rawCosine(vectors['prabowo_2']!, vectors['trump_0']!), greaterThan(0.9));
  });

  test('impostor pair is rejected in the centered space', () {
    final result = space.compare(
      vectors['prabowo_2']!,
      vectors['trump_0']!,
      threshold: threshold,
    );
    expect(result.score, closeTo(0.306, 0.005));
    expect(result.isMatch, isFalse);
    expect(result.isDegenerate, isFalse);
  });

  test('every cross-identity pair is rejected', () {
    final impostors = [
      ('prabowo_0', 'trump_0'),
      ('prabowo_2', 'trump_2'),
      ('prabowo_2', 'trump_3'),
      ('prabowo_3', 'trump_0'),
    ];
    for (final (left, right) in impostors) {
      final result =
          space.compare(vectors[left]!, vectors[right]!, threshold: threshold);
      expect(
        result.isMatch,
        isFalse,
        reason: '$left vs $right scored ${result.score}',
      );
    }
  });

  test('genuine pairs are accepted', () {
    final genuine = [
      ('prabowo_0', 'prabowo_3'),
      ('trump_0', 'trump_3'),
      ('trump_0', 'trump_2'),
    ];
    for (final (left, right) in genuine) {
      final result =
          space.compare(vectors[left]!, vectors[right]!, threshold: threshold);
      expect(
        result.isMatch,
        isTrue,
        reason: '$left vs $right scored ${result.score}',
      );
      expect(result.score, greaterThanOrEqualTo(threshold));
    }
  });

  test('genuine pair keeps a margin above the threshold', () {
    final result = space.compare(
      vectors['prabowo_0']!,
      vectors['prabowo_3']!,
      threshold: threshold,
    );
    expect(result.score, closeTo(0.995, 0.005));
  });

  test('zero vector is reported as degenerate instead of scored', () {
    final result = space.compare(
      List<double>.filled(FaceEmbeddingSpace.dimension, 0),
      vectors['prabowo_0']!,
      threshold: threshold,
    );
    expect(result.isDegenerate, isTrue);
    expect(result.isMatch, isFalse);
    expect(result.score, isNull);
  });

  test('vector collapsed onto the reference mean is reported as degenerate', () {
    final result = space.compare(
      List<double>.of(space.mean),
      vectors['prabowo_0']!,
      threshold: threshold,
    );
    expect(result.isDegenerate, isTrue);
    expect(result.score, isNull);
  });

  test('isUsable rejects degenerate vectors and accepts real ones', () {
    expect(
      space.isUsable(List<double>.filled(FaceEmbeddingSpace.dimension, 0)),
      isFalse,
    );
    expect(space.isUsable(List<double>.of(space.mean)), isFalse);
    expect(
      space.isUsable(List<double>.filled(FaceEmbeddingSpace.dimension, 0.01)),
      isFalse,
    );
    expect(space.isUsable(vectors['prabowo_0']!), isTrue);
  });

  test('mismatched dimensions are rejected', () {
    expect(
      () => space.compare(<double>[0, 0], vectors['prabowo_0']!,
          threshold: threshold),
      throwsArgumentError,
    );
  });
}
