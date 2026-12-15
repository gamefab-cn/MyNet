import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../helper/helper_contract.dart';
import 'windows/uac_launcher.dart';

/// Client used by the unprivileged UI to control the elevated TUN helper.
class HelperClient {
  final Directory dataDir;
  final String helperExePath;
  final http.Client _http;

  int? _port;
  String? _token;

  HelperClient({
    required this.dataDir,
    required this.helperExePath,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  File get stateFile =>
      File(p.join(dataDir.path, 'runtime', helperStateFileName));

  bool get hasSession => _port != null && _token != null;

  HelperState? readState() {
    try {
      if (!stateFile.existsSync()) return null;
      final decoded = jsonDecode(stateFile.readAsStringSync());
      if (decoded is! Map) return null;
      return HelperState.fromJson(decoded.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  Future<HelperStatus> status({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final json = await _request('GET', '/status', timeout: timeout);
    return HelperStatus.fromJson(json);
  }

  /// Queries an already-running helper without launching a new one.
  Future<HelperStatus?> statusIfRunning() async {
    final state = readState();
    if (state == null) return null;
    _port = state.port;
    _token = state.token;
    try {
      return await status();
    } catch (_) {
      _port = null;
      _token = null;
      return null;
    }
  }

  Future<bool> _reuseExisting(HelperState state) async {
    _port = state.port;
    _token = state.token;
    try {
      await status();
      return true;
    } catch (_) {
      _port = null;
      _token = null;
      return false;
    }
  }

  /// Starts the elevated helper if it is not already answering.
  Future<HelperStatus> ensureStarted({
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final existing = readState();
    if (existing != null && await _reuseExisting(existing)) {
      return status();
    }
    try {
      if (stateFile.existsSync()) stateFile.deleteSync();
    } catch (_) {
      // A stale state file is replaced by the helper.
    }
    if (!File(helperExePath).existsSync()) {
      throw HelperApiException(0, '找不到 TUN 助手：$helperExePath');
    }
    final launch = await Isolate.run(() {
      final result = UacLauncher.launch(
        executablePath: helperExePath,
        arguments: ['--data-dir', dataDir.path],
      );
      return {'success': result.success, 'errorCode': result.errorCode};
    });
    if (launch['success'] != true) {
      final code = (launch['errorCode'] as num?)?.toInt() ?? 0;
      if (code == 1223) throw const UacCancelledException();
      throw HelperApiException(0, '启动 TUN 助手失败（Win32 错误 $code）');
    }
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final state = readState();
      if (state == null) continue;
      _port = state.port;
      _token = state.token;
      try {
        return await status(timeout: const Duration(seconds: 1));
      } catch (_) {
        // The helper may still be starting; keep polling.
      }
    }
    throw const HelperApiException(
      0,
      '提权助手未响应，请检查 UAC 提示或查看 runtime/helper.log',
    );
  }

  Future<HelperStatus> startTunnel({
    required String configPath,
    bool killSwitch = false,
  }) async {
    await ensureStarted();
    final json = await _request(
      'POST',
      '/start',
      body: {'configPath': configPath, 'killSwitch': killSwitch},
      timeout: const Duration(seconds: 30),
    );
    return HelperStatus.fromJson(json);
  }

  Future<void> heartbeat() async {
    await _request('POST', '/heartbeat', timeout: const Duration(seconds: 2));
  }

  Future<HelperStatus> engageKillSwitch() async {
    final json = await _request(
      'POST',
      '/killswitch',
      timeout: const Duration(seconds: 15),
    );
    return HelperStatus.fromJson(json);
  }

  /// Stops a helper left running by a previous MyNet process without
  /// triggering a new UAC prompt. Errors are swallowed because the helper has
  /// its own idle timeout.
  Future<void> stopIfRunning() async {
    final state = readState();
    if (state == null) {
      _port = null;
      _token = null;
      return;
    }
    _port = state.port;
    _token = state.token;
    try {
      await stop();
    } catch (_) {
      _port = null;
      _token = null;
    }
  }

  Future<void> stop() async {
    if (!hasSession) return;
    try {
      await _request('POST', '/stop', timeout: const Duration(seconds: 10));
    } finally {
      _port = null;
      _token = null;
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final port = _port;
    final token = _token;
    if (port == null || token == null) {
      throw const HelperApiException(0, 'TUN 助手尚未启动');
    }
    final uri = Uri.parse('http://127.0.0.1:$port$path');
    final headers = <String, String>{
      HttpHeaders.authorizationHeader: 'Bearer $token',
      HttpHeaders.contentTypeHeader: 'application/json',
    };
    http.Response response;
    try {
      switch (method) {
        case 'GET':
          response = await _http.get(uri, headers: headers).timeout(timeout);
        case 'POST':
          response = await _http
              .post(
                uri,
                headers: headers,
                body: body == null ? null : jsonEncode(body),
              )
              .timeout(timeout);
        default:
          throw UnsupportedError('不支持的 HTTP 方法 $method');
      }
    } on TimeoutException catch (e) {
      throw HelperApiException(0, 'TUN 助手请求超时：${e.message ?? path}');
    } on SocketException {
      throw const HelperApiException(0, 'TUN 助手连接失败');
    }
    Map<String, dynamic> decoded = {};
    if (response.body.isNotEmpty) {
      try {
        final value = jsonDecode(response.body);
        if (value is Map) decoded = value.cast<String, dynamic>();
      } catch (_) {
        // Fall through to status handling.
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HelperApiException(
        response.statusCode,
        decoded['error'] as String? ?? 'TUN 助手返回 HTTP ${response.statusCode}',
      );
    }
    return decoded;
  }

  void close() => _http.close();
}
