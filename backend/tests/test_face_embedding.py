import math
import unittest

from app.core.face_templates import (
    EMBEDDING_DIMENSIONS,
    InvalidEmbedding,
    cosine_similarity,
    decode_embedding,
    encode_embedding,
    normalize_embedding,
)


class FaceEmbeddingTests(unittest.TestCase):
    def test_round_trip_preserves_normalized_values(self) -> None:
        values = [0.0] * (EMBEDDING_DIMENSIONS - 1) + [2.0]
        encoded = encode_embedding(values)
        decoded = decode_embedding(encoded)
        self.assertTrue(math.isclose(decoded[-1], 1.0, rel_tol=1e-6))
        self.assertTrue(math.isclose(cosine_similarity(decoded, decoded), 1.0))

    def test_rejects_bad_shapes_and_zero_vectors(self) -> None:
        with self.assertRaises(InvalidEmbedding):
            normalize_embedding([1.0] * 10)
        with self.assertRaises(InvalidEmbedding):
            normalize_embedding([0.0] * EMBEDDING_DIMENSIONS)
        with self.assertRaises(InvalidEmbedding):
            normalize_embedding([float("nan")] * EMBEDDING_DIMENSIONS)

    def test_cosine_similarity_separates_vectors(self) -> None:
        same = [1.0, 0.0] + [0.0] * (EMBEDDING_DIMENSIONS - 2)
        other = [0.0, 1.0] + [0.0] * (EMBEDDING_DIMENSIONS - 2)
        self.assertAlmostEqual(cosine_similarity(same, same), 1.0)
        self.assertAlmostEqual(cosine_similarity(same, other), 0.0)


if __name__ == "__main__":
    unittest.main()