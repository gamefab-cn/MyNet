import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Minimal client for sing-box's Clash-compatible local API.
class ClashApiClient {
  final int port;
  final String secret;

  const ClashApiClient({required this.port, required this.secret});

  Uri _uri(String path) => Uri.parse('http://127.0.0.1:$port$path');

  Future<bool> ping({
    Duration timeout = const Duration(milliseconds: 700),
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 2);
    try {
      final request = await client.getUrl(_uri('/version')).timeout(timeout);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      final response = await request.close().timeout(timeout);
      await response.drain<void>();
      return response.statusCode == HttpStatus.ok;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>?> getJson(
    String path, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_uri(path)).timeout(timeout);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      final response = await request.close().timeout(timeout);
      final text = await utf8.decoder.bind(response).join().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) return null;
      final decoded = jsonDecode(text);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> post(
    String path, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 2);
    try {
      final request = await client.postUrl(_uri(path)).timeout(timeout);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      final response = await request.close().timeout(timeout);
      await response.drain<void>();
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Flushes sing-box's in-memory DNS cache and fake-ip cache via Clash API.
  Future<bool> flushDnsCache({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final dnsOk = await post('/cache/dns/flush', timeout: timeout);
    final fakeIpOk = await post('/cache/fakeip/flush', timeout: timeout);
    return dnsOk || fakeIpOk;
  }

  /// Measures HTTP latency through a named proxy/outbound.
  ///
  /// Sing-box's Clash API returns `{"delay": <milliseconds>}` on success.
  Future<int?> delay({
    required String proxyTag,
    required String url,
    int timeoutMs = 5000,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = Duration(milliseconds: timeoutMs + 1000)
      ..idleTimeout = const Duration(seconds: 5);
    try {
      final path =
          '/proxies/${Uri.encodeComponent(proxyTag)}/delay'
          '?timeout=$timeoutMs&url=${Uri.encodeQueryComponent(url)}';
      final target = Uri.parse('http://127.0.0.1:$port$path');
      final request = await client
          .getUrl(target)
          .timeout(Duration(milliseconds: timeoutMs + 1000));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      final response = await request.close().timeout(
        Duration(milliseconds: timeoutMs + 1000),
      );
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(Duration(milliseconds: timeoutMs + 1000));
      if (response.statusCode != HttpStatus.ok) return null;
      final decoded = jsonDecode(text);
      if (decoded is Map && decoded['delay'] is num) {
        return (decoded['delay'] as num).toInt();
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
