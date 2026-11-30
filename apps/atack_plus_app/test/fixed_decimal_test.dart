import 'package:flutter_test/flutter_test.dart';
import 'package:atack_plus/src/fixed_decimal.dart';

void main() {
  group('FixedDecimal parsing and storage', () {
    test('parses scales used by the SQLite schema exactly', () {
      expect(
        FixedDecimal.parse('12.34', scale: 2, precision: 5).sqliteValue,
        1234,
      );
      expect(
        FixedDecimal.parse('1.234', scale: 3, precision: 10).sqliteValue,
        1234,
      );
      expect(
        FixedDecimal.parse('1.000001', scale: 6, precision: 18).sqliteValue,
        1000001,
      );
    });

    test('rejects excess precision, exponent notation, and overflow', () {
      expect(
        () => FixedDecimal.parse('1.001', scale: 2, precision: 5),
        throwsFormatException,
      );
      expect(
        () => FixedDecimal.parse('1e2', scale: 2, precision: 5),
        throwsFormatException,
      );
      expect(
        () => FixedDecimal.parse('1000', scale: 2, precision: 5),
        throwsRangeError,
      );
    });

    test('formats fixed scale and preserves negative values', () {
      expect(
        FixedDecimal.parse('-0.05', scale: 2, precision: 5).toString(),
        '-0.05',
      );
      expect(
        FixedDecimal.parse('2', scale: 3, precision: 10).toString(),
        '2.000',
      );
    });
  });

  group('FixedDecimal arithmetic', () {
    test('addition and subtraction require matching scales', () {
      final a = FixedDecimal.parse('1.25', scale: 2, precision: 5);
      final b = FixedDecimal.parse('2.50', scale: 2, precision: 5);
      expect((a + b).toString(), '3.75');
      expect((b - a).toString(), '1.25');
      expect(
        () => a + FixedDecimal.parse('1.250', scale: 3, precision: 10),
        throwsArgumentError,
      );
    });

    test('multiplication rescales to requested output scale', () {
      final quantity = FixedDecimal.parse('2.5000', scale: 4, precision: 18);
      final unitPrice = FixedDecimal.parse('3.2000', scale: 4, precision: 18);
      expect(
        quantity
            .multiplyTo(unitPrice, outputScale: 4, outputPrecision: 18)
            .toString(),
        '8.0000',
      );
    });

    test('division uses requested output scale', () {
      final amount = FixedDecimal.parse('10.0000', scale: 4, precision: 18);
      final quantity = FixedDecimal.parse('4.0000', scale: 4, precision: 18);
      expect(
        amount
            .divideTo(quantity, outputScale: 4, outputPrecision: 18)
            .toString(),
        '2.5000',
      );
    });

    test('rounds ties away from zero', () {
      final positive = FixedDecimal.parse('1.005', scale: 3, precision: 10);
      final negative = FixedDecimal.parse('-1.005', scale: 3, precision: 10);
      final one = FixedDecimal.parse('1', scale: 0, precision: 10);
      expect(
        positive
            .multiplyTo(one, outputScale: 2, outputPrecision: 10)
            .toString(),
        '1.01',
      );
      expect(
        negative
            .multiplyTo(one, outputScale: 2, outputPrecision: 10)
            .toString(),
        '-1.01',
      );
    });

    test('division by zero and result overflow are rejected', () {
      final one = FixedDecimal.parse('1.00', scale: 2, precision: 5);
      final zero = FixedDecimal.parse('0.00', scale: 2, precision: 5);
      expect(
        () => one.divideTo(zero, outputScale: 2, outputPrecision: 5),
        throwsArgumentError,
      );
      final large = FixedDecimal.parse('999.99', scale: 2, precision: 5);
      expect(
        () => large + one,
        throwsRangeError,
      );
    });

    test('comparison aligns scales without floating point', () {
      final a = FixedDecimal.parse('1.20', scale: 2, precision: 5);
      final b = FixedDecimal.parse('1.2000', scale: 4, precision: 18);
      expect(a.compareTo(b), 0);
      expect(a, b);
    });
  });
}
