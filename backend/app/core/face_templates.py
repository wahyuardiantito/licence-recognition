"""Validation and binary encoding for FaceNet-512 embeddings."""

from __future__ import annotations

import math
import struct
from typing import Iterable, Sequence


EMBEDDING_DIMENSIONS = 512
_MIN_NORM = 1e-6


class InvalidEmbedding(ValueError):
    pass


def normalize_embedding(values: Sequence[float]) -> tuple[float, ...]:
    """Validate dimensions/values and return an L2-normalized float tuple."""
    if len(values) != EMBEDDING_DIMENSIONS:
        raise InvalidEmbedding(
            f"Embedding must contain exactly {EMBEDDING_DIMENSIONS} values"
        )
    for value in values:
        if not isinstance(value, (int, float)) or not math.isfinite(value):
            raise InvalidEmbedding("Embedding values must be finite numbers")

    norm = math.sqrt(sum(float(value) ** 2 for value in values))
    if norm < _MIN_NORM:
        raise InvalidEmbedding("Embedding must not be a zero vector")
    return tuple(float(value) / norm for value in values)


def encode_embedding(values: Iterable[float]) -> bytes:
    normalized = normalize_embedding(tuple(values))
    return struct.pack(f"<{EMBEDDING_DIMENSIONS}f", *normalized)


def decode_embedding(blob: bytes) -> tuple[float, ...]:
    if len(blob) != EMBEDDING_DIMENSIONS * 4:
        raise InvalidEmbedding("Stored embedding has an unexpected size")
    return struct.unpack(f"<{EMBEDDING_DIMENSIONS}f", blob)


def cosine_similarity(left: Sequence[float], right: Sequence[float]) -> float:
    """Cosine similarity for already normalized or raw equal-length vectors."""
    if len(left) != len(right) or not left:
        raise InvalidEmbedding("Embeddings must have equal non-zero length")
    left_norm = math.sqrt(sum(float(value) ** 2 for value in left))
    right_norm = math.sqrt(sum(float(value) ** 2 for value in right))
    if left_norm < _MIN_NORM or right_norm < _MIN_NORM:
        raise InvalidEmbedding("Embeddings must not be zero vectors")
    return sum(float(a) * float(b) for a, b in zip(left, right)) / (
        left_norm * right_norm
    )