import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../util/log_redactor.dart';
import 'clash_api.dart';

enum CoreRuntimeState { stopped, starting, running, stopping, failed }

enum CoreFlavor { singBox, mihomo }

class CoreCheckResult {
  final bool ok;
  final String output;

  const CoreCheckResult({required this.ok, required this.output});
}

/// Owns a sing-box process and exposes lifecycle, logs and a Clash API probe.
class CoreManager {
  final String corePath;
  final String logPath;
  final String? workingDirectory;
  final int maxLogBytes;
  final CoreFlavor flavor;

  Process? _process;
  CoreRuntimeState _state = CoreRuntimeState.stopped;
  String? _lastError;
  int? _apiPort;
  String? _apiSecret;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  final StreamController<String> _logs = StreamController.broadcast();
  final StreamController<CoreRuntimeState> _stateStream =
      StreamController.broadcast();
  final List<String> _recent = [];

  CoreManager({
    required this.corePath,
    required this.logPath,
    this.workingDirectory,
    this.maxLogBytes = 5 * 1024 * 1024,
    this.flavor = CoreFlavor.singBox,
  });

  CoreRuntimeState get state => _state;
  String? get lastError => _lastError;
  int? get pid => _process?.pid;
  int? get apiPort => _apiPort;
  String? get apiSecret => _apiSecret;
  bool get isRunning => _state == CoreRuntimeState.running;
  Stream<String> get logs => _logs.stream;
  Stream<CoreRuntimeState> get states => _stateStream.stream;
  List<String> get recentLogs => List.unmodifiable(_recent);

  void _setState(CoreRuntimeState state, {String? error}) {
    _state = state;
    if (error != null) _lastError = error;
    if (!_stateStream.isClosed) _stateStream.add(state);
  }

  Future<String> version({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final result = await Process.run(
        corePath,
        flavor == CoreFlavor.mihomo ? ['-v'] : ['version'],
        workingDirectory: workingDirectory,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(timeout);
      final text = '${result.stdout}${result.stderr}'.trim();
      return text.split('\n').first;
    } on TimeoutException {
      return '读取核心版本超时';
    } catch (e) {
      return '无法读取核心版本：$e';
    }
  }

  Future<CoreCheckResult> checkConfig(String configPath) async {
    try {
      final result = await Process.run(
        corePath,
        flavor == CoreFlavor.mihomo
            ? [
                '-t',
                '-f',
                configPath,
                if (workingDirectory != null) ...['-d', workingDirectory!],
              ]
            : ['check', '-c', configPath, '--disable-color'],
        workingDirectory: workingDirectory,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final output = LogRedactor.redact(
        '${result.stdout}${result.stderr}'.trim(),
      );
      return CoreCheckResult(ok: result.exitCode == 0, output: output);
    } catch (e) {
      return CoreCheckResult(ok: false, output: '无法启动核心：$e');
    }
  }

  Future<bool> start({
    required String configPath,
    required int apiPort,
    required String apiSecret,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (_state == CoreRuntimeState.running ||
        _state == CoreRuntimeState.starting) {
      await stop();
    }
    _apiPort = apiPort;
    _apiSecret = apiSecret;
    _lastError = null;
    _recent.clear();
    _rotateLogIfNeeded();
    _setState(CoreRuntimeState.starting);

    try {
      final process = await Process.start(
        corePath,
        flavor == CoreFlavor.mihomo
            ? [
                '-f',
                configPath,
                if (workingDirectory != null) ...['-d', workingDirectory!],
              ]
            : ['run', '-c', configPath, '--disable-color'],
        workingDirectory: workingDirectory,
        runInShell: false,
      );
      _process = process;
      _stdoutSub = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);
      _stderrSub = process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);
      unawaited(
        process.exitCode.then((code) {
          if (!identical(_process, process)) return;
          _process = null;
          if (_state == CoreRuntimeState.stopping) {
            _setState(CoreRuntimeState.stopped);
          } else {
            _setState(CoreRuntimeState.failed, error: '核心进程已退出（退出码 $code）');
          }
        }),
      );
    } catch (e) {
      _setState(CoreRuntimeState.failed, error: '无法启动核心：$e');
      return false;
    }

    final client = ClashApiClient(port: apiPort, secret: apiSecret);
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (_process == null) break;
      if (await client.ping()) {
        _setState(CoreRuntimeState.running);
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }

    final wasRunning = _process != null;
    if (wasRunning) {
      await stop();
    }
    final tail = _recent.isEmpty ? '' : _recent.last;
    _setState(
      CoreRuntimeState.failed,
      error: tail.isEmpty ? '核心启动超时，未通过本地 API 健康检查' : '核心启动失败：$tail',
    );
    return false;
  }

  Future<void> stop() async {
    final process = _process;
    if (process == null) {
      _setState(CoreRuntimeState.stopped);
      await _closeSubscriptions();
      return;
    }
    _setState(CoreRuntimeState.stopping);
    try {
      process.kill();
      await process.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
    } catch (_) {
      // The process may already have exited.
    }
    if (identical(_process, process)) _process = null;
    await _closeSubscriptions();
    _setState(CoreRuntimeState.stopped);
  }

  Future<void> _closeSubscriptions() async {
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _stdoutSub = null;
    _stderrSub = null;
  }

  void _appendLog(String line) {
    final redacted = LogRedactor.redact(line);
    _recent.add(redacted);
    if (_recent.length > 200) _recent.removeAt(0);
    try {
      final file = File(logPath);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('$redacted\n', mode: FileMode.append, flush: true);
    } catch (_) {
      // Logging must never break the proxy.
    }
    if (!_logs.isClosed) _logs.add(redacted);
  }

  void _rotateLogIfNeeded() {
    try {
      final file = File(logPath);
      if (file.existsSync() && file.lengthSync() > maxLogBytes) {
        final old = File('$logPath.1');
        if (old.existsSync()) old.deleteSync();
        file.renameSync(old.path);
      }
    } catch (_) {
      // Ignore rotation failures.
    }
  }

  Future<void> dispose() async {
    await stop();
    await _logs.close();
    await _stateStream.close();
  }
}
