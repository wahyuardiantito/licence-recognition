class PilotFaceMatchPolicy {
  static bool isAutomaticMatch({
    required bool modelValidated,
    required double? similarity,
    required double threshold,
  }) {
    return modelValidated &&
        similarity != null &&
        similarity.isFinite &&
        similarity >= threshold;
  }
}
