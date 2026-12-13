/// Exact decimal backed by a SQLite-safe scaled integer.
///
/// `precision` is the total number of decimal digits in the scaled integer;
/// values are bounded to 18 digits so they fit in a signed SQLite INTEGER.
/// Use explicit output scale/precision for multiplication and division.
final class FixedDecimal implements Comparable<FixedDecimal> {
  FixedDecimal._(this.scaledValue, this.scaleDigits, this.precision);

  final int scaledValue;
  final int scaleDigits;
  final int precision;

  int get sqliteValue => scaledValue;

  static BigInt _pow10(int exponent) => BigInt.from(10).pow(exponent);

  static void _validateShape(int scale, int precision) {
    if (precision < 1 || precision > 18) {
      throw RangeError.range(precision, 1, 18, 'precision');
    }
    if (scale < 0 || scale > precision) {
      throw RangeError.range(scale, 0, precision, 'scale');
    }
  }

  static void _checkValue(BigInt value, int precision) {
    final limit = _pow10(precision) - BigInt.one;
    if (value < -limit || value > limit) {
      throw RangeError('FixedDecimal exceeds precision $precision');
    }
  }

  factory FixedDecimal.fromScaledInt(
    int value, {
    required int scale,
    required int precision,
  }) {
    _validateShape(scale, precision);
    final big = BigInt.from(value);
    _checkValue(big, precision);
    return FixedDecimal._(value, scale, precision);
  }

  /// Parses decimal text exactly. Excess fractional digits are rejected.
  factory FixedDecimal.parse(
    String input, {
    required int scale,
    required int precision,
  }) {
    _validateShape(scale, precision);
    final value = input.trim();
    final match = RegExp(r'^([+-]?)([0-9]+)(?:\.([0-9]+))?$').firstMatch(value);
    if (match == null) {
      throw FormatException('Expected a plain decimal value', input);
    }
    final fractionText = match.group(3) ?? '';
    if (fractionText.length > scale) {
      throw FormatException('Expected at most $scale fractional digits', input);
    }
    final whole = BigInt.parse(match.group(2)!);
    final fraction = BigInt.parse(
      fractionText.padRight(scale, '0').isEmpty
          ? '0'
          : fractionText.padRight(scale, '0'),
    );
    final magnitude = whole * _pow10(scale) + fraction;
    final signed = match.group(1) == '-' ? -magnitude : magnitude;
    _checkValue(signed, precision);
    return FixedDecimal._(signed.toInt(), scale, precision);
  }

  void _requireSameScale(FixedDecimal other) {
    if (scaleDigits != other.scaleDigits) {
      throw ArgumentError('Values must have the same scale');
    }
  }

  FixedDecimal operator +(FixedDecimal other) {
    _requireSameScale(other);
    final value = BigInt.from(scaledValue) + BigInt.from(other.scaledValue);
    _checkValue(value, precision);
    return FixedDecimal._(value.toInt(), scaleDigits, precision);
  }

  FixedDecimal operator -(FixedDecimal other) {
    _requireSameScale(other);
    final value = BigInt.from(scaledValue) - BigInt.from(other.scaledValue);
    _checkValue(value, precision);
    return FixedDecimal._(value.toInt(), scaleDigits, precision);
  }

  /// Multiplies values and rounds to an explicitly selected result scale.
  FixedDecimal multiplyTo(
    FixedDecimal other, {
    required int outputScale,
    required int outputPrecision,
  }) {
    _validateShape(outputScale, outputPrecision);
    var numerator = BigInt.from(scaledValue) * BigInt.from(other.scaledValue);
    final exponent = scaleDigits + other.scaleDigits - outputScale;
    if (exponent >= 0) {
      return _fromRounded(
        _divideRounded(numerator, _pow10(exponent)),
        outputScale,
        outputPrecision,
      );
    }
    numerator *= _pow10(-exponent);
    return _fromRounded(numerator, outputScale, outputPrecision);
  }

  /// Divides values and rounds to an explicitly selected result scale.
  FixedDecimal divideTo(
    FixedDecimal other, {
    required int outputScale,
    required int outputPrecision,
  }) {
    _validateShape(outputScale, outputPrecision);
    if (other.scaledValue == 0) {
      throw ArgumentError.value(other, 'other', 'Cannot divide by zero');
    }
    var numerator = BigInt.from(scaledValue);
    var denominator = BigInt.from(other.scaledValue);
    final exponent = other.scaleDigits + outputScale - scaleDigits;
    if (exponent >= 0) {
      numerator *= _pow10(exponent);
    } else {
      denominator *= _pow10(-exponent);
    }
    return _fromRounded(
      _divideRounded(numerator, denominator),
      outputScale,
      outputPrecision,
    );
  }

  static FixedDecimal _fromRounded(BigInt value, int scale, int precision) {
    _checkValue(value, precision);
    return FixedDecimal._(value.toInt(), scale, precision);
  }

  static BigInt _divideRounded(BigInt numerator, BigInt denominator) {
    var quotient = numerator ~/ denominator;
    final remainder = numerator.remainder(denominator).abs();
    if (remainder * BigInt.two >= denominator.abs()) {
      quotient += numerator.isNegative == denominator.isNegative
          ? BigInt.one
          : -BigInt.one;
    }
    return quotient;
  }

  @override
  int compareTo(FixedDecimal other) {
    final commonScale = scaleDigits > other.scaleDigits
        ? scaleDigits
        : other.scaleDigits;
    final left = BigInt.from(scaledValue) * _pow10(commonScale - scaleDigits);
    final right =
        BigInt.from(other.scaledValue) *
        _pow10(commonScale - other.scaleDigits);
    return left.compareTo(right);
  }

  @override
  bool operator ==(Object other) =>
      other is FixedDecimal && compareTo(other) == 0;

  @override
  int get hashCode {
    var value = BigInt.from(scaledValue);
    var scale = scaleDigits;
    while (scale > 0 && value.remainder(BigInt.from(10)) == BigInt.zero) {
      value ~/= BigInt.from(10);
      scale--;
    }
    return Object.hash(value, scale);
  }

  @override
  String toString() {
    final negative = scaledValue < 0;
    final digits = BigInt.from(scaledValue)
        .abs()
        .toString()
        .padLeft(scaleDigits + 1, '0');
    if (scaleDigits == 0) {
      return '${negative ? '-' : ''}$digits';
    }
    final whole = digits.substring(0, digits.length - scaleDigits);
    final fraction = digits.substring(digits.length - scaleDigits);
    return '${negative ? '-' : ''}$whole.$fraction';
  }
}
