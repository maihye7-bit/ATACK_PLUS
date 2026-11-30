import 'package:flutter_test/flutter_test.dart';
import 'package:atack_plus/src/fixed_decimal.dart';
import 'package:atack_plus/src/fixed_decimal_sqlite_codec.dart';

void main() {
  group('FixedDecimalSqliteCodec', () {
    test('encodes scaled INTEGER values and preserves null', () {
      final amount = FixedDecimal.parse('12.3456', scale: 4, precision: 18);
      expect(FixedDecimalSqliteCodec.encode(amount, scale: 4), 123456);
      expect(FixedDecimalSqliteCodec.encode(null, scale: 4), isNull);
    });

    test('rejects a scale mismatch when encoding', () {
      final amount = FixedDecimal.parse('12.34', scale: 2, precision: 18);
      expect(
        () => FixedDecimalSqliteCodec.encode(amount, scale: 4),
        throwsArgumentError,
      );
    });

    test('decodes legacy INTEGER as a whole decimal quantity', () {
      final value = FixedDecimalSqliteCodec.decodeLegacy(
        12,
        scale: 4,
        precision: 18,
      );
      expect(value?.toString(), '12.0000');
      expect(value?.sqliteValue, 120000);
    });

    test('decodes legacy REAL only when it fits the target scale', () {
      final value = FixedDecimalSqliteCodec.decodeLegacy(
        12.3456,
        scale: 4,
        precision: 18,
      );
      expect(value?.toString(), '12.3456');
    });

    test('rejects legacy REAL requiring rounding', () {
      expect(
        () => FixedDecimalSqliteCodec.decodeLegacy(
          12.34567,
          scale: 4,
          precision: 18,
        ),
        throwsFormatException,
      );
    });

    test('rejects non-finite and unsafe large legacy REAL values', () {
      expect(
        () => FixedDecimalSqliteCodec.decodeLegacy(
          double.infinity,
          scale: 4,
          precision: 18,
        ),
        throwsFormatException,
      );
      expect(
        () => FixedDecimalSqliteCodec.decodeLegacy(
          1e15,
          scale: 4,
          precision: 18,
        ),
        throwsFormatException,
      );
    });

    test('preserves null and parses decimal text exactly', () {
      expect(
        FixedDecimalSqliteCodec.decodeLegacy(
          null,
          scale: 4,
          precision: 18,
        ),
        isNull,
      );
      expect(
        FixedDecimalSqliteCodec.decodeLegacy(
          '0.0001',
          scale: 4,
          precision: 18,
        )?.sqliteValue,
        1,
      );
    });

    test('rejects unsupported legacy value types', () {
      expect(
        () => FixedDecimalSqliteCodec.decodeLegacy(
          true,
          scale: 4,
          precision: 18,
        ),
        throwsFormatException,
      );
    });
  });
}
