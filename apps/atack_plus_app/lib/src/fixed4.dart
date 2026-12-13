/// Exact fixed-point value with four decimal places.
///
/// The stored integer is the value multiplied by 10,000. Persist this integer
/// in SQLite INTEGER columns; never persist a Dart double for money or stock.
final class Fixed4 implements Comparable<Fixed4> {
  Fixed4._(this.scaledValue);

  static const int scale = 10000;
  static final BigInt _scale = BigInt.from(scale);
  static final BigInt _max = BigInt.parse('999999999999999999');
  static final BigInt _min = -_max;

  /// The exact value multiplied by [scale].
  final int scaledValue;

  static final Fixed4 zero = Fixed4._(0);

  factory Fixed4.fromScaledInt(int value) {
    final big = BigInt.from(value);
    _checkRange(big);
    return Fixed4._(value);
  }

  /// Parses a decimal string without passing through binary floating point.
  ///
  /// More than four fractional digits are rejected rather than silently
  /// rounded. Use [multiply] or [divide] when a calculation needs rounding.
  factory Fixed4.parse(String input) {
    final value = input.trim();
    final match = RegExp(r'^([+-]?)([0-9]+)(?:\.([0-9]{1,4}))?$')
        .firstMatch(value);
    if (match == null) {
      throw FormatException('Expected a decimal with at most 4 places', input);
    }

    final sign = match.group(1) == '-' ? -1 : 1;
    final whole = BigInt.parse(match.group(2)!);
    final fractionText = (match.group(3) ?? '').padRight(4, '0');
    final fraction = fractionText.isEmpty
        ? BigInt.zero
        : BigInt.parse(fractionText);
    final scaled = (whole * _scale + fraction) * BigInt.from(sign);
    _checkRange(scaled);
    return Fixed4._(scaled.toInt());
  }

  /// Creates a value from a calculation expressed in scaled integer units.
  factory Fixed4._checked(BigInt value) {
    _checkRange(value);
    return Fixed4._(value.toInt());
  }

  static void _checkRange(BigInt value) {
    if (value < _min || value > _max) {
      throw RangeError('Fixed4 value exceeds the supported 18-digit range');
    }
  }

  /// Integer value suitable for a SQLite INTEGER column.
  int get sqliteValue => scaledValue;

  Fixed4 operator +(Fixed4 other) => Fixed4._checked(
    BigInt.from(scaledValue) + BigInt.from(other.scaledValue),
  );

  Fixed4 operator -(Fixed4 other) => Fixed4._checked(
    BigInt.from(scaledValue) - BigInt.from(other.scaledValue),
  );

  Fixed4 operator -() => Fixed4._checked(-BigInt.from(scaledValue));

  /// Multiplies two four-place values and rounds the result to four places.
  /// Ties are rounded away from zero.
  Fixed4 multiply(Fixed4 other) {
    final product = BigInt.from(scaledValue) * BigInt.from(other.scaledValue);
    return Fixed4._checked(_divideRounded(product, _scale));
  }

  /// Divides by [other] and rounds the result to four places.
  /// Ties are rounded away from zero.
  Fixed4 divide(Fixed4 other) {
    if (other.scaledValue == 0) {
      throw ArgumentError.value(other, 'other', 'Cannot divide by zero');
    }
    final numerator = BigInt.from(scaledValue) * _scale;
    return Fixed4._checked(
      _divideRounded(numerator, BigInt.from(other.scaledValue)),
    );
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
  int compareTo(Fixed4 other) => scaledValue.compareTo(other.scaledValue);

  bool operator <(Fixed4 other) => compareTo(other) < 0;
  bool operator <=(Fixed4 other) => compareTo(other) <= 0;
  bool operator >(Fixed4 other) => compareTo(other) > 0;
  bool operator >=(Fixed4 other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is Fixed4 && other.scaledValue == scaledValue;

  @override
  int get hashCode => scaledValue.hashCode;

  @override
  String toString() {
    final negative = scaledValue < 0;
    final digits = scaledValue.abs().toString().padLeft(5, '0');
    final whole = digits.substring(0, digits.length - 4);
    final fraction = digits.substring(digits.length - 4);
    return '${negative ? '-' : ''}$whole.$fraction';
  }
}
