import 'dart:convert';

/// Decodes a Base64 or Base64URL payload into UTF-8 text.
///
/// Returns `null` when the input is not valid Base64. Whitespace is ignored
/// because many subscription providers wrap long lines.
String? tryDecodeBase64Text(String input) {
  var cleaned = input.replaceAll(RegExp(r'\s+'), '');
  if (cleaned.isEmpty) return null;
  cleaned = cleaned.replaceAll('-', '+').replaceAll('_', '/');
  final remainder = cleaned.length % 4;
  if (remainder == 1) return null;
  if (remainder != 0) {
    cleaned = cleaned.padRight(cleaned.length + (4 - remainder), '=');
  }
  try {
    final bytes = base64.decode(cleaned);
    return utf8.decode(bytes);
  } catch (_) {
    return null;
  }
}
