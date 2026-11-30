import 'package:flutter/widgets.dart';
import 'package:flutter_zxing/scanner.dart';

import 'owner_store_locator.dart';

/// Opens a camera scanner and returns a validated, non-secret store locator.
///
/// The QR code is only an account locator. This function performs no
/// authentication, account lookup, device registration, or authorization.
Future<OwnerStoreLocator?> scanOwnerStoreLocator(
  BuildContext context,
) async {
  final barcode = await scanBarcode(
    context,
    formats: {BarcodeFormat.qrCode},
    hint: 'وجّه الكاميرا نحو رمز QR الخاص بالمتجر',
    check: (candidate) {
      try {
        OwnerStoreLocator.parseQrPayload(candidate.text);
        return null;
      } on FormatException {
        return const ScanVerdict.reject(
          title: 'رمز متجر غير صالح',
          message: 'امسح رمز QR الخاص بمتجر ATACK PLUS.',
        );
      }
    },
  );

  if (barcode == null) return null;
  return OwnerStoreLocator.parseQrPayload(barcode.text);
}
