import 'package:flutter_test/flutter_test.dart';
import 'package:platrecognition/features/pilot/pilot_face_template_store.dart';

void main() {
  group('centeredCosineSimilarity', () {
    test('distinguishes different patterns over a shared positive baseline', () {
      final first = List<double>.filled(
        PilotFaceTemplateStore.embeddingDimension,
        100,
      )..[0] = 110;
      final second = List<double>.filled(
        PilotFaceTemplateStore.embeddingDimension,
        100,
      )..[1] = 110;

      expect(
        PilotFaceTemplateStore.centeredCosineSimilarity(first, second),
        lessThan(0.75),
      );
    });

    test('returns a high score for the same embedding', () {
      final embedding = List<double>.generate(
        PilotFaceTemplateStore.embeddingDimension,
        (index) => index.toDouble(),
      );

      expect(
        PilotFaceTemplateStore.centeredCosineSimilarity(
          embedding,
          embedding,
        ),
        closeTo(1, 1e-12),
      );
    });

    test('rejects embeddings without feature variation', () {
      final embedding = List<double>.filled(
        PilotFaceTemplateStore.embeddingDimension,
        1,
      );

      expect(
        () => PilotFaceTemplateStore.centeredCosineSimilarity(
          embedding,
          embedding,
        ),
        throwsArgumentError,
      );
    });
  });
}
