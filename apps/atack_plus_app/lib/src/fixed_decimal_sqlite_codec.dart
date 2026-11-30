import 'fixed_decimal.dart';

/// Encodes exact decimals as SQLite INTEGER values scaled by 10^scale.
///
/// Legacy NUMERIC-affinity columns may return INTEGER or REAL values. This
/// codec treats those values as ordinary decimal quantities and refuses REAL
/// values that cannot be represented exactly at the requested scale. It is a
/// conversion primitive, not a complete database migration.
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
  /// `null` remains null. INTEGER and decimal TEXT values are parsed exactly.
  /// REAL values are accepted only when scaling produces an exactly integral
  /// value within IEEE-754's exact integer range (2^53 - 1).
  static FixedDecimal? decodeLegacy(
    Object? raw, {
    required int scale,
    required int precision,
  }) {
    if (raw == null) return null;

    if (raw is int || raw is String) {
      return FixedDecimal.parse(
        raw.toString(),
        scale: scale,
        precision: precision,
      );
    }

    if (raw is double) {
      if (!raw.isFinite) {
        throw FormatException('Legacy REAL must be finite', raw);
      }
      final factor = _pow10AsDouble(scale);
      final scaled = raw * factor;
      const maxExactInteger = 9007199254740991.0;
      if (!scaled.isFinite ||
          scaled.abs() > maxExactInteger ||
          scaled != scaled.roundToDouble()) {
        throw FormatException(
          'Legacy REAL is not exactly representable at scale $scale',
          raw,
        );
      }
      final integer = scaled.toInt();
      if (integer.toDouble() != scaled) {
        throw FormatException('Legacy REAL conversion is not exact', raw);
      }
      return FixedDecimal.fromScaledInt(
        integer,
        scale: scale,
        precision: precision,
      );
    }

    throw FormatException(
      'Unsupported legacy SQLite value type: ${raw.runtimeType}',
      raw,
    );
  }

  static double _pow10AsDouble(int scale) {
    if (scale < 0 || scale > 18) {
      throw RangeError.range(scale, 0, 18, 'scale');
    }
    var factor = 1.0;
    for (var i = 0; i < scale; i++) {
      factor *= 10.0;
    }
    return factor;
  }
}
