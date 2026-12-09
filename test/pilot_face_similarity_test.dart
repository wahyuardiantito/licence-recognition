import 'package:flutter_test/flutter_test.dart';
import 'package:platrecognition/features/pilot/pilot_face_similarity.dart';

void main() {
  group('PilotFaceSimilarity.cosine', () {
    test('scores a genuine pair above the matching threshold', () {
      final enrolled = <double>[0.62, -0.18, 0.44, 0.51, -0.33];
      final live = <double>[0.58, -0.22, 0.47, 0.49, -0.29];

      expect(
        PilotFaceSimilarity.cosine(enrolled, live),
        greaterThan(0.95),
      );
    });

    test('scores an impostor pair below the matching threshold', () {
      final enrolled = <double>[0.62, -0.18, 0.44, 0.51, -0.33];
      final impostor = <double>[-0.41, 0.57, 0.22, -0.38, 0.49];

      expect(
        PilotFaceSimilarity.cosine(enrolled, impostor),
        lessThan(0.5),
      );
    });

    test('is invariant to vector scale', () {
      final a = <double>[1, 2, -3, 4];
      final b = <double>[2, 4, -6, 8];

      expect(PilotFaceSimilarity.cosine(a, b), closeTo(1, 1e-9));
    });

    test('returns zero for a zero vector', () {
      expect(PilotFaceSimilarity.cosine(<double>[0, 0, 0], <double>[1, 2, 3]), 0);
    });

    test('rejects mismatched dimensions', () {
      expect(
        () => PilotFaceSimilarity.cosine(<double>[1, 2], <double>[1, 2, 3]),
        throwsArgumentError,
      );
    });
  });
}
