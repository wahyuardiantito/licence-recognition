String? extractPlateNumber(String recognizedText) {
  final normalized = recognizedText
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9]+'), ' ')
      .trim();
  if (normalized.isEmpty) return null;

  final match = RegExp(
    r'(?:^|[^A-Z0-9])([A-Z]{1,2})\s*(\d{1,4})(?!\s*\d)(?:\s*([A-Z]{1,3}))?(?![A-Z0-9])',
  ).firstMatch(normalized);
  if (match == null) return null;

  final region = match.group(1)!;
  final number = match.group(2)!;
  final suffix = match.group(3);
  return suffix == null ? '$region $number' : '$region $number $suffix';
}