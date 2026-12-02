import 'dart:convert';

import 'package:crypto/crypto.dart';

class SellerIdentity {
  const SellerIdentity._();

  static String normalizePhone(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty || !RegExp(r'^[0-9+().\s-]+$').hasMatch(trimmed)) {
      throw const FormatException('Enter a valid phone number.');
    }

    final compact = trimmed.replaceAll(RegExp(r'[\s().-]'), '');
    late final String normalized;
    if (compact.startsWith('+')) {
      normalized = compact;
    } else if (compact.startsWith('00')) {
      normalized = '+${compact.substring(2)}';
    } else if (RegExp(r'^0[0-9]{9}$').hasMatch(compact)) {
      normalized = '+213${compact.substring(1)}';
    } else {
      throw const FormatException(
        'Use an Algerian national number or an international number.',
      );
    }

    if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(normalized)) {
      throw const FormatException('Enter a valid international phone number.');
    }
    return normalized;
  }

  static String phoneHash(String normalizedPhone) =>
      sha256.convert(utf8.encode(normalizedPhone)).toString();

  static String authEmail(String normalizedPhone) =>
      'seller-${phoneHash(normalizedPhone)}@auth.atack.invalid';
}
