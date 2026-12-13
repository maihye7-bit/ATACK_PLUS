import 'package:flutter_test/flutter_test.dart';
import 'package:atack_plus/src/fixed4.dart';

void main() {
  group('Fixed4 parsing and representation', () {
    test('parses exact decimal strings without floating point', () {
      expect(Fixed4.parse('123.4567').sqliteValue, 1234567);
      expect(Fixed4.parse('-0.0001').sqliteValue, -1);
      expect(Fixed4.parse('7').toString(), '7.0000');
      expect(Fixed4.parse('+0.5').toString(), '0.5000');
    });

    test('rejects excess precision and malformed values', () {
      expect(() => Fixed4.parse('1.00001'), throwsFormatException);
      expect(() => Fixed4.parse('1e3'), throwsFormatException);
      expect(() => Fixed4.parse('.5'), throwsFormatException);
    });

    test('rejects values outside the 18-digit storage contract', () {
      expect(() => Fixed4.parse('100000000000000.0000'), throwsRangeError);
    });
  });

  group('Fixed4 arithmetic', () {
    test('addition and subtraction remain exact', () {
      expect((Fixed4.parse('0.1') + Fixed4.parse('0.2')).toString(), '0.3000');
      expect(
        (Fixed4.parse('1.0000') - Fixed4.parse('0.0001')).toString(),
        '0.9999',
      );
    });

    test('multiplication rounds ties away from zero', () {
      expect(
        Fixed4.parse('1.0000').multiply(Fixed4.parse('0.3333')).toString(),
        '0.3333',
      );
      expect(
        Fixed4.parse('0.0001').multiply(Fixed4.parse('0.5000')).toString(),
        '0.0001',
      );
      expect(
        Fixed4.parse('-0.0001').multiply(Fixed4.parse('0.5000')).toString(),
        '-0.0001',
      );
    });

    test('division rounds ties away from zero', () {
      expect(
        Fixed4.parse('1.0000').divide(Fixed4.parse('3.0000')).toString(),
        '0.3333',
      );
      expect(
        Fixed4.parse('0.0001').divide(Fixed4.parse('2.0000')).toString(),
        '0.0001',
      );
    });

    test('division by zero is rejected', () {
      expect(
        () => Fixed4.parse('1.0000').divide(Fixed4.zero),
        throwsArgumentError,
      );
    });
  });

  test('supports value equality and ordering', () {
    expect(Fixed4.parse('2.5'), Fixed4.parse('2.5000'));
    expect(Fixed4.parse('2.4') < Fixed4.parse('2.5'), isTrue);
  });
}
