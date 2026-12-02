import 'package:atack_plus/src/seller_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SellerIdentity.normalizePhone', () {
    test('normalizes Algerian national numbers and common separators', () {
      expect(SellerIdentity.normalizePhone('0550 12-34-56'), '+213550123456');
    });

    test('normalizes international numbers with a 00 prefix', () {
      expect(
        SellerIdentity.normalizePhone('00 213 (550) 123 456'),
        '+213550123456',
      );
    });

    test('rejects ambiguous local numbers and invalid characters', () {
      expect(
        () => SellerIdentity.normalizePhone('550123456'),
        throwsFormatException,
      );
      expect(
        () => SellerIdentity.normalizePhone('+213abc123456'),
        throwsFormatException,
      );
    });
  });

  test(
    'derives a stable internal auth identity without exposing the phone',
    () {
      const phone = '+213550123456';

      expect(
        SellerIdentity.authEmail(phone),
        matches(RegExp(r'^seller-[0-9a-f]{64}@auth\.atack\.invalid$')),
      );
      expect(SellerIdentity.authEmail(phone), SellerIdentity.authEmail(phone));
      expect(SellerIdentity.authEmail(phone), isNot(contains(phone)));
    },
  );
}
