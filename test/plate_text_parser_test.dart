import 'package:flutter_test/flutter_test.dart';
import 'package:platrecognition/features/plate/plate_text_parser.dart';

void main() {
  group('extractPlateNumber', () {
    test('normalizes a standard Indonesian plate number', () {
      expect(extractPlateNumber('B 1234 XYZ'), 'B 1234 XYZ');
    });

    test('handles punctuation, mixed case, and surrounding text', () {
      expect(
        extractPlateNumber('Plat: b.1234-xyz | berlaku 07/27'),
        'B 1234 XYZ',
      );
    });

    test('supports plate numbers without a letter suffix', () {
      expect(extractPlateNumber('D 1'), 'D 1');
    });

    test('does not return a date without a plate number', () {
      expect(extractPlateNumber('Masa berlaku 12/2027'), isNull);
    });

    test('rejects a number with more than four digits', () {
      expect(extractPlateNumber('B 12345 XYZ'), isNull);
    });

    test('returns null when no plate number is present', () {
      expect(extractPlateNumber('Tidak ada plat terbaca'), isNull);
    });
  });
}