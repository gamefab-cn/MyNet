import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

/// Elevated helper HTTP service.
///
/// The service only listens on loopback, requires a per-run bearer token, and
/// validates every sing-box config against [ConfigGuard] before execution.
class MyNetHelperServer {
  static const String _firewallRuleName = 'MyNetKillSwitch';

  final Directory dataDir;
  final String corePath;
  final String coreWorkingDirectory;
  final File logFile;
  final Duration idleTimeout;
  final Duration startupTimeout;

  HttpServer? _server;
  CoreManager? _core;
  Timer? _watchdog;
  final Completer<void> _done = Completer<void>();
  final String _token = newSecret(32);
  final DateTime _createdAt = DateTime.now();
  DateTime _lastActivity = DateTime.now();
  String _state = 'idle';
  String? _error;
  String? _configHash;
  String? _startedAt;
  int? _apiPort;
  bool _shuttingDown = false;
  bool _killSwitch = false;
  bool _blocked = false;
  bool _trippingKillSwitch = false;

  MyNetHelperServer({
    required this.dataDir,
    required this.corePath,
    required this.coreWorkingDirectory,
    required this.logFile,
    this.idleTimeout = const Duration(seconds: 20),
    this.startupTimeout = const Duration(seconds: 120),
  });

  Future<void> get done => _done.future;

  File get stateFile =>
      File(p.join(dataDir.path, 'runtime', helperStateFileName));

  Future<void> start() async {
    final runtimeDir = Directory(p.join(dataDir.path, 'runtime'));
    runtimeDir.createSync(recursive: true);
    logFile.parent.createSync(recursive: true);
    await _clearKillSwitchBlock();
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _writeState();
    _log('助手已启动，PID=$pid，端口=${_server!.port}');
    _server!.listen(
      _handleRequest,
      onError: (Object error, StackTrace stack) {
        _log('HTTP 服务错误：$error');
      },
    );
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) => _checkIdle());
    // On Windows, watching SIGTERM throws asynchronously even inside a try
    // block. The helper is stopped through /stop, the idle watchdog, or the
    // parent process; Ctrl+C in a console terminates it directly.
    if (!Platform.isWindows) {
      for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm]) {
        try {
          signal.watch().listen((_) {
            _log('收到退出信号');
            unawaited(shutdown());
          });
        } catch (_) {
          // Not all signals are available on every platform.
        }
      }
    }
  }

  void _writeState() {
    final stateFile = this.stateFile;
    stateFile.parent.createSync(recursive: true);
    final temp = File('${stateFile.path}.tmp');
    temp.writeAsStringSync(
      jsonEncode(
        HelperState(
          pid: pid,
          port: _server!.port,
          token: _token,
          startedAt: _createdAt.toUtc().toIso8601String(),
        ).toJson(),
      ),
      flush: true,
    );
    if (stateFile.existsSync()) stateFile.deleteSync();
    temp.renameSync(stateFile.path);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final auth = request.headers.value(HttpHeaders.authorizationHeader);
      if (auth != 'Bearer $_token') {
        await _json(request.response, 401, {'error': '未授权'});
        return;
      }
      _lastActivity = DateTime.now();
      final path = request.uri.path;
      switch (request.method) {
        case 'GET':
          if (path == '/status') {
            await _json(request.response, 200, status().toJson());
          } else {
            await _json(request.response, 404, {'error': '未找到接口'});
          }
        case 'POST':
          if (path == '/heartbeat') {
            await request.drain<void>();
            await _json(request.response, 200, {'ok': true});
          } else if (path == '/killswitch') {
            await request.drain<void>();
            if (!_blocked) await _tripKillSwitch('上游核心或 UI 请求启用 Kill Switch');
            await _json(
              request.response,
              _blocked ? 200 : 500,
              status().toJson(),
            );
          } else if (path == '/start') {
            final body = await _readJsonBody(request);
            await _start(request.response, body);
          } else if (path == '/stop') {
            await request.drain<void>();
            await _json(request.response, 200, {'ok': true});
            unawaited(shutdown());
          } else {
            await _json(request.response, 404, {'error': '未找到接口'});
          }
        default:
          await _json(request.response, 405, {'error': '不支持的请求方法'});
      }
    } catch (e) {
      _log('处理请求失败：$e');
      try {
        await _json(request.response, 500, {'error': '助手内部错误：$e'});
      } catch (_) {
        // Response may already be closed.
      }
    }
  }

  Future<Map<String, dynamic>> _readJsonBody(HttpRequest request) async {
    final chunks = <int>[];
    await for (final chunk in request) {
      chunks.addAll(chunk);
      if (chunks.length > 1024 * 1024) {
        throw const FormatException('请求体过大');
      }
    }
    if (chunks.isEmpty) return {};
    final decoded = jsonDecode(utf8.decode(chunks));
    return decoded is Map ? decoded.cast<String, dynamic>() : {};
  }

  Future<void> _json(
    HttpResponse response,
    int statusCode,
    Map<String, dynamic> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  HelperStatus status() {
    if (_blocked) {
      return HelperStatus(
        state: 'blocked',
        running: false,
        corePid: null,
        error: _error,
        configHash: _configHash,
        startedAt: _startedAt,
        apiPort: _apiPort,
      );
    }
    final core = _core;
    if (core != null) {
      if (core.state == CoreRuntimeState.failed) {
        _state = 'failed';
        _error = core.lastError;
      } else if (core.state == CoreRuntimeState.running) {
        _state = 'running';
      }
    }
    return HelperStatus(
      state: _state,
      running: core?.isRunning ?? false,
      corePid: core?.pid,
      error: _error ?? core?.lastError,
      configHash: _configHash,
      startedAt: _startedAt,
      apiPort: _apiPort,
    );
  }

  Future<void> _start(HttpResponse response, Map<String, dynamic> body) async {
    final killSwitch = body['killSwitch'] == true;
    final wasBlocked = _blocked;
    final configPathRaw = body['configPath'];
    if (configPathRaw is! String || configPathRaw.trim().isEmpty) {
      await _json(response, 400, {'error': '缺少 configPath'});
      return;
    }
    final configFile = File(configPathRaw);
    if (!_isInsideDataDir(configFile.path)) {
      await _json(response, 400, {'error': '配置文件路径必须位于 MyNet 数据目录内'});
      return;
    }
    if (!configFile.existsSync()) {
      await _json(response, 400, {'error': '配置文件不存在'});
      return;
    }
    if (configFile.lengthSync() > 1024 * 1024) {
      await _json(response, 400, {'error': '配置文件过大'});
      return;
    }
    final String text;
    final Map<String, dynamic> config;
    try {
      text = configFile.readAsStringSync();
      final decoded = jsonDecode(text);
      if (decoded is! Map) throw const FormatException('配置不是对象');
      config = decoded.cast<String, dynamic>();
    } catch (e) {
      await _json(response, 400, {'error': '配置文件不是有效 JSON：$e'});
      return;
    }
    final guardErrors = ConfigGuard.validate(config, dataDir: dataDir.path);
    if (guardErrors.isNotEmpty) {
      await _json(response, 400, {'error': guardErrors.join('；')});
      return;
    }

    await _stopCore();
    _state = 'starting';
    _error = null;
    _configHash = sha256.convert(utf8.encode(text)).toString();
    _startedAt = DateTime.now().toUtc().toIso8601String();

    final clash = (config['experimental'] as Map?)?['clash_api'] as Map?;
    final controller = clash?['external_controller'];
    final secret = clash?['secret'];
    if (controller is! String || secret is! String) {
      _state = 'failed';
      _error = '配置缺少 Clash API 地址或密钥';
      await _json(response, 400, {'error': _error});
      return;
    }
    final colon = controller.lastIndexOf(':');
    final apiPort = colon < 0
        ? null
        : int.tryParse(controller.substring(colon + 1));
    if (apiPort == null) {
      _state = 'failed';
      _error = 'Clash API 地址无效';
      await _json(response, 400, {'error': _error});
      return;
    }
    _apiPort = apiPort;

    final core = CoreManager(
      corePath: corePath,
      logPath: p.join(dataDir.path, 'runtime', 'core.log'),
      workingDirectory: coreWorkingDirectory,
    );
    final check = await core.checkConfig(configFile.path);
    if (!check.ok) {
      _state = 'failed';
      _error = '配置校验失败：${check.output}';
      await core.dispose();
      await _json(response, 400, {'error': _error});
      return;
    }
    if (_blocked) {
      await _clearKillSwitchBlock();
      _blocked = false;
    }
    _killSwitch = killSwitch;
    final started = await core.start(
      configPath: configFile.path,
      apiPort: apiPort,
      apiSecret: secret,
      timeout: const Duration(seconds: 15),
    );
    if (!started) {
      _state = 'failed';
      _error = core.lastError ?? '提权核心启动失败';
      await core.dispose();
      _apiPort = null;
      if (wasBlocked && killSwitch) {
        await _tripKillSwitch('重新连接核心失败');
      }
      await _json(response, 500, {'error': _error});
      return;
    }
    _core = core;
    core.states.listen((state) {
      if (state == CoreRuntimeState.failed && identical(_core, core)) {
        _onCoreFailed(core.lastError ?? 'TUN 核心异常退出');
      }
    });
    _state = 'running';
    _error = null;
    await _json(response, 200, status().toJson());
  }

  bool _isInsideDataDir(String path) {
    final root = p.normalize(p.absolute(dataDir.path)).toLowerCase();
    final normalized = p.normalize(p.absolute(path)).toLowerCase();
    return p.isWithin(root, normalized);
  }

  Future<void> _stopCore() async {
    final core = _core;
    _core = null;
    _apiPort = null;
    if (core != null) {
      await core.dispose();
    }
    if (!_shuttingDown && !_blocked) _state = 'idle';
  }

  void _checkIdle() {
    if (_shuttingDown) return;
    if (_blocked) return;
    final now = DateTime.now();
    final core = _core;
    if (core == null && now.difference(_createdAt) > startupTimeout) {
      _log('等待启动超时，助手退出');
      unawaited(shutdown());
      return;
    }
    if (now.difference(_lastActivity) > idleTimeout) {
      if (_killSwitch && _core != null) {
        _log('心跳超时，触发 Kill Switch');
        unawaited(_tripKillSwitch('UI 心跳超时'));
      } else {
        _log('心跳超时，停止核心并退出助手');
        unawaited(shutdown());
      }
    }
  }

  Future<void> shutdown() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    _watchdog?.cancel();
    await _clearKillSwitchBlock();
    await _stopCore();
    try {
      await _server?.close(force: true);
    } catch (_) {
      // Ignore close errors.
    }
    try {
      if (stateFile.existsSync()) stateFile.deleteSync();
    } catch (_) {
      // Best effort.
    }
    _log('助手已退出');
    if (!_done.isCompleted) _done.complete();
  }

  void _onCoreFailed(String message) {
    if (_shuttingDown) return;
    _state = 'failed';
    _error = message;
    if (_killSwitch) {
      unawaited(_tripKillSwitch('TUN 核心异常退出：$message'));
    }
  }

  Future<void> _tripKillSwitch(String reason) async {
    if (_shuttingDown || _blocked || _trippingKillSwitch) return;
    _trippingKillSwitch = true;
    try {
      await _removeKillSwitchRule();
      final saved = await _saveFirewallState();
      final firewallEnabled = saved && await _enableFirewallProfiles();
      final ruleAdded = firewallEnabled && await _addKillSwitchRule();
      final ok = saved && firewallEnabled && ruleAdded;
      if (!ok) {
        await _removeKillSwitchRule();
        await _restoreFirewallState();
      }
      _blocked = ok;
      await _stopCore();
      _state = ok ? 'blocked' : 'failed';
      _error = ok ? 'Kill Switch 已阻断外网：$reason' : 'Kill Switch 启用失败：$reason';
      _log(_error!);
    } finally {
      _trippingKillSwitch = false;
    }
  }

  Future<bool> _addKillSwitchRule() async {
    try {
      final result = await Process.run('netsh', [
        'advfirewall',
        'firewall',
        'add',
        'rule',
        'name=$_firewallRuleName',
        'dir=out',
        'action=block',
        'enable=yes',
        'profile=any',
      ]);
      if (result.exitCode != 0) {
        _log('添加 Kill Switch 防火墙规则失败：${result.stderr}');
        return false;
      }
      return true;
    } catch (e) {
      _log('添加 Kill Switch 防火墙规则异常：$e');
      return false;
    }
  }

  Future<void> _removeKillSwitchRule() async {
    try {
      await Process.run('netsh', [
        'advfirewall',
        'firewall',
        'delete',
        'rule',
        'name=$_firewallRuleName',
      ]);
    } catch (_) {
      // Best effort.
    }
  }

  File get _killSwitchStateFile =>
      File(p.join(dataDir.path, 'runtime', 'killswitch_state.json'));

  Future<void> _clearKillSwitchBlock() async {
    await _removeKillSwitchRule();
    await _restoreFirewallState();
  }

  Future<bool> _saveFirewallState() async {
    try {
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'Get-NetFirewallProfile | Select-Object Name,Enabled | ConvertTo-Json -Compress',
      ]);
      if (result.exitCode != 0) {
        _log('读取防火墙状态失败：${result.stderr}');
        return false;
      }
      final decoded = jsonDecode(result.stdout.toString().trim());
      final rawList = decoded is List ? decoded : [decoded];
      final profiles = <Map<String, dynamic>>[];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final name = raw['Name'] ?? raw['name'];
        final enabledRaw = raw['Enabled'] ?? raw['enabled'];
        final bool? enabled = enabledRaw is bool
            ? enabledRaw
            : enabledRaw is num
            ? enabledRaw != 0
            : null;
        if (name is! String || enabled == null) continue;
        if (!const {'Domain', 'Private', 'Public'}.contains(name)) continue;
        profiles.add({'name': name, 'enabled': enabled});
      }
      if (profiles.isEmpty) {
        _log('未解析到 Windows 防火墙配置');
        return false;
      }
      _killSwitchStateFile.parent.createSync(recursive: true);
      _killSwitchStateFile.writeAsStringSync(
        jsonEncode({'profiles': profiles}),
        flush: true,
      );
      return true;
    } catch (e) {
      _log('保存防火墙状态失败：$e');
      return false;
    }
  }

  Future<bool> _enableFirewallProfiles() async {
    try {
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'Set-NetFirewallProfile -Profile Domain,Private,Public -Enabled True',
      ]);
      if (result.exitCode != 0) {
        _log('启用 Windows 防火墙失败：${result.stderr}');
        return false;
      }
      return true;
    } catch (e) {
      _log('启用 Windows 防火墙异常：$e');
      return false;
    }
  }

  Future<void> _restoreFirewallState() async {
    final file = _killSwitchStateFile;
    if (!file.existsSync()) return;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      final raw = decoded is Map ? decoded['profiles'] : null;
      if (raw is! List) return;
      final commands = <String>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final name = item['name'];
        final enabled = item['enabled'];
        if (name is! String ||
            enabled is! bool ||
            !const {'Domain', 'Private', 'Public'}.contains(name)) {
          continue;
        }
        commands.add(
          'Set-NetFirewallProfile -Profile $name -Enabled \$${enabled ? 'true' : 'false'}',
        );
      }
      if (commands.isNotEmpty) {
        final result = await Process.run('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          commands.join('; '),
        ]);
        if (result.exitCode != 0) {
          _log('恢复 Windows 防火墙状态失败：${result.stderr}');
          return;
        }
      }
      file.deleteSync();
    } catch (e) {
      _log('恢复防火墙状态异常：$e');
    }
  }

  void _log(String message) {
    final line = '[${DateTime.now().toIso8601String()}] $message';
    try {
      logFile.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    } catch (_) {
      // Ignore log failures.
    }
    try {
      stdout.writeln(line);
    } catch (_) {
      // stdout may not be attached in elevated mode.
    }
  }
}
