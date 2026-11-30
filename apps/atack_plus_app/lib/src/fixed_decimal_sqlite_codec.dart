import 'fixed_decimal.dart';

/// Encodes exact decimals as SQLite INTEGER values scaled by 10^scale.
///
/// Legacy NUMERIC-affinity columns may return INTEGER or REAL values. REAL
/// values are interpreted through their shortest round-trip decimal string;
/// values with more fractional digits than the target scale are rejected.
/// This is a conversion primitive, not a complete database migration.
final class FixedDecimalSqliteCodec {
  const FixedDecimalSqliteCodec._();

  /// Returns the scaled INTEGER suitable for a SQLite bind parameter.
  static int? encode(FixedDecimal? value, {required int scale}) {
    if (value == null) return null;
    if (value.scaleDigits != scale) {
      throw ArgumentError.value(
        value.scaleDigits,
        'value.scaleDigits',
        'Expected scale $scale',
      );
    }
    return value.sqliteValue;
  }

  /// Reads a legacy decimal value without silently rounding it.
  ///
  /// Null remains null. INTEGER and decimal TEXT values are parsed exactly.
  /// REAL values are parsed from their shortest round-trip decimal form.
  static FixedDecimal? decodeLegacy(
    Object? raw, {
    required int scale,
    required int precision,
  }) {
    if (raw == null) return null;

    if (raw is int || raw is String) {
      try {
        return FixedDecimal.parse(
          raw.toString(),
          scale: scale,
          precision: precision,
        );
      } on RangeError catch (error) {
        throw FormatException('Legacy decimal exceeds target precision', raw);
      }
    }

    if (raw is double) {
      if (!raw.isFinite) {
        throw FormatException('Legacy REAL must be finite', raw);
      }

      try {
        final value = FixedDecimal.parse(
          raw.toString(),
          scale: scale,
          precision: precision,
        );
        const maxExactInteger = 9007199254740991;
        if (value.sqliteValue.abs() > maxExactInteger) {
          throw FormatException(
            'Legacy REAL exceeds the safe scaled-integer range',
            raw,
          );
        }
        return value;
      } on RangeError {
        throw FormatException('Legacy REAL exceeds target precision', raw);
      }
    }

    throw FormatException(
      'Unsupported legacy SQLite value type: ${raw.runtimeType}',
      raw,
    );
  }
}
