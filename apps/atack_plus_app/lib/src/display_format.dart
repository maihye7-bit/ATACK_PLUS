import 'package:atack_plus/src/fixed_decimal.dart';

/// Formats an exact decimal for display without losing stored precision.
///
/// Trailing fractional zeros and a trailing decimal point are removed, so
/// `4.0000` shows as `4`, `3.5000` as `3.5` and `0.3000` as `0.3`.
String formatDisplayDecimal(FixedDecimal value) {
  final text = value.toString();
  if (!text.contains('.')) return text;
  final trimmed = text
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return trimmed.isEmpty || trimmed == '-0' ? '0' : trimmed;
}

/// Formats a stored numeric value for display only.
///
/// Non-numeric or empty values are shown as an em dash.
String formatDisplayNumber(Object? value) {
  if (value == null || value.toString().isEmpty) return '—';
  final text = switch (value) {
    final num number => number.toStringAsFixed(4),
    _ => value.toString(),
  };
  try {
    return formatDisplayDecimal(
      FixedDecimal.parse(text, scale: 4, precision: 18),
    );
  } on Object {
    return value.toString();
  }
}

/// Formats a stored date or timestamp for display without changing data.
///
/// Date-only values stay as `YYYY-MM-DD`. Timestamps become
/// `YYYY-MM-DD HH:mm` in UTC.
String formatDisplayDateTime(Object? value) {
  if (value == null) return '—';
  final text = value.toString().trim();
  if (text.isEmpty) return '—';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return text;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return text;
  final utc = parsed.toUtc();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-'
      '${two(utc.day)} ${two(utc.hour)}:${two(utc.minute)}';
}

/// Keeps a technical identifier (phone, code) in left-to-right order inside
/// right-to-left text by wrapping it in Unicode left-to-right isolates.
String formatLtrIdentifier(String value) => '\u2066$value\u2069';
