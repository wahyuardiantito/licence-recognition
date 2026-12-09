import 'package:flutter_test/flutter_test.dart';
import 'package:platrecognition/features/pilot/pilot_face_match_policy.dart';

void main() {
  group('PilotFaceMatchPolicy.isAutomaticMatch', () {
    test('rejects a high score when the model is not validated', () {
      expect(
        PilotFaceMatchPolicy.isAutomaticMatch(
          modelValidated: false,
          similarity: 1,
          threshold: 0.70,
        ),
        isFalse,
      );
    });

    test('accepts a threshold-passing score only for a validated model', () {
      expect(
        PilotFaceMatchPolicy.isAutomaticMatch(
          modelValidated: true,
          similarity: 0.75,
          threshold: 0.70,
        ),
        isTrue,
      );
      expect(
        PilotFaceMatchPolicy.isAutomaticMatch(
          modelValidated: true,
          similarity: 0.69,
          threshold: 0.70,
        ),
        isFalse,
      );
      expect(
        PilotFaceMatchPolicy.isAutomaticMatch(
          modelValidated: true,
          similarity: 0.70,
          threshold: 0.70,
        ),
        isTrue,
      );
    });

    test('rejects missing and non-finite scores', () {
      expect(
        PilotFaceMatchPolicy.isAutomaticMatch(
          modelValidated: true,
          similarity: null,
          threshold: 0.70,
        ),
        isFalse,
      );
      expect(
        PilotFaceMatchPolicy.isAutomaticMatch(
          modelValidated: true,
          similarity: double.nan,
          threshold: 0.70,
        ),
        isFalse,
      );
    });
  });
}
