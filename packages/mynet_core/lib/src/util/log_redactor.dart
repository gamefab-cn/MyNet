/// Redacts credentials that can appear in logs or diagnostic exports.
class LogRedactor {
  const LogRedactor._();

  static final RegExp _jsonSecret = RegExp(
    r'("(?:password|passwd|uuid|secret|token|authorization|private_key|public_key|short_id|obfs[_-]password|auth)"\s*:\s*)("[^"]*"|\[[^\]]*\]|[^,}\s]+)',
    caseSensitive: false,
  );
  static final RegExp _bearer = RegExp(
    r'(Bearer\s+)[A-Za-z0-9._\-]+',
    caseSensitive: false,
  );
  static final RegExp _urlUserInfo = RegExp(
    r'(\b[a-zA-Z][a-zA-Z0-9+.\-]*://)([^/\s@]+)@',
  );
  static final RegExp _querySecret = RegExp(
    r'([?&](?:token|key|secret|password|passwd|auth|uuid|token)=)[^&\s]+',
    caseSensitive: false,
  );

  static String redact(String input) {
    return input
        .replaceAllMapped(_jsonSecret, (m) => '${m[1]}"***"')
        .replaceAllMapped(_bearer, (m) => '${m[1]}***')
        .replaceAllMapped(_urlUserInfo, (m) => '${m[1]}***@')
        .replaceAllMapped(_querySecret, (m) => '${m[1]}***');
  }

  /// Keeps enough of a URL to identify the provider while hiding credentials.
  static String redactUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return '***';
    final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    final path = uri.path.isEmpty ? '' : uri.path;
    return '${uri.scheme}://$authority$path${uri.hasQuery ? '?***' : ''}';
  }
}
