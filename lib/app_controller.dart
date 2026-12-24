import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

import 'platform/android_vpn_bridge.dart';
import 'platform/app_platform.dart';
import 'version.dart';

/// Application state and orchestration for the MyNet desktop UI.
class AppController extends ChangeNotifier {
  AppController({
    this.dataDirOverride,
    this.exeDirOverride,
    this.autoConnectOnStartup = true,
  });

  static const String _latencyTestUrl =
      'https://cp.cloudflare.com/generate_204';
  static const int _latencyTimeoutMs = 5000;

  final String? dataDirOverride;
  final String? exeDirOverride;
  final bool autoConnectOnStartup;

  late Directory dataDir;
  late String exeDirPath;
  late String corePath;
  late String mihomoPath;
  late String helperPath;
  late ConfigStore store;
  late AppSettings settings;
  final List<ProxyProfile> profiles = [];
  final List<Subscription> subscriptions = [];
  final List<RuleSetEntry> ruleSets = [];
  late RoutingConfig routing;
  late DnsConfig dns;
  final List<String> warnings = [];
  final List<String> logs = [];

  late CoreManager core;
  late CoreManager mihomo;
  late SystemProxyService systemProxy;
  late HelperClient helper;
  late SubscriptionService subscriptionService;
  late RuleSetService ruleSetService;
  late UpdateService updateService;
  final AndroidVpnBridge androidVpn = AndroidVpnBridge();
  StreamSubscription<Map<String, dynamic>>? _androidEventsSub;

  bool _initialized = false;
  bool _busy = false;
  bool _connected = false;
  ProxyMode? _connectedMode;
  bool _configDirty = false;
  String? error;
  String statusMessage = '正在初始化';
  String? coreVersion;
  HelperStatus? helperStatus;
  bool _shuttingDown = false;
  Timer? _heartbeatTimer;
  Timer? _autoUpdateTimer;
  Timer? _initialSubTimer;
  Timer? _initialRuleSetTimer;
  Timer? _initialUpdateTimer;
  Timer? _logNotifyTimer;
  Future<void>? _ensuringRuleSetsFuture;
  bool _heartbeatInFlight = false;
  bool _autoUpdating = false;
  bool _disposed = false;
  LaunchAtLogin? _launchAtLogin;
  bool _usingMihomo = false;
  int? _activeApiPort;
  String? _activeApiSecret;
  final Map<String, int?> latencyResults = {};
  final Set<String> latencyTesting = {};
  bool _latencyBatchRunning = false;
  bool _killSwitchTripped = false;
  final List<UpdateManifest> availableReleases = [];
  String? selectedReleaseVersion;
  String? updateError;
  String? updateStatus;
  bool _updateBusy = false;
  double? _updateProgress;
  Timer? _updateTimer;
  Future<List<HotkeyAction>> Function(RoutingHotkeys hotkeys)? onSyncHotkeys;
  RoutingMode? _pendingRoutingMode;
  bool _pendingRoutingForceReconnect = false;
  bool _pendingRoutingConnectIfDisconnected = false;
  String? _pendingRoutingSource;

  bool get initialized => _initialized;
  bool get busy => _busy;
  bool get connected => _connected;
  ProxyMode? get connectedMode => _connectedMode;
  bool get configDirty => _configDirty;
  bool get coreExists => File(corePath).existsSync();
  bool get helperExists => File(helperPath).existsSync();
  bool get mihomoExists => File(mihomoPath).existsSync();
  String get dataDirPath => dataDir.path;
  String get statusText => statusMessage;
  bool get latencyBatchRunning => _latencyBatchRunning;
  bool get latencyBusy => latencyTesting.isNotEmpty || _latencyBatchRunning;
  bool get killSwitchTripped => _killSwitchTripped;
  UpdateManifest? get selectedRelease {
    if (availableReleases.isEmpty) return null;
    final selected = selectedReleaseVersion;
    if (selected != null) {
      for (final item in availableReleases) {
        if (item.version == selected) return item;
      }
    }
    return availableReleases.first;
  }

  UpdateManifest? get availableUpdate {
    if (availableReleases.isEmpty) return null;
    final latest = availableReleases.first;
    return latest.isNewerThan(appVersion) ? latest : null;
  }
  bool get updateBusy => _updateBusy;
  double? get updateProgress => _updateProgress;

  ProxyProfile? get activeProfile {
    for (final profile in profiles) {
      if (profile.id == settings.activeProfileId) return profile;
    }
    return null;
  }

  int get activeNodeCount => profiles.where((p) => p.enabled).length;

  Future<void> initialize() async {
    if (_initialized) return;
    final executable = File(Platform.resolvedExecutable);
    exeDirPath = exeDirOverride ?? executable.parent.path;
    dataDir = await AppPlatform.resolveDefaultDataDir(
      exeDirPath: exeDirPath,
      override: dataDirOverride,
    );
    store = ConfigStore(dataDir);
    store.ensureLayout();
    store.ensureDefaults();
    settings = store.loadSettings();
    profiles
      ..clear()
      ..addAll(store.loadProfiles());
    subscriptions
      ..clear()
      ..addAll(store.loadSubscriptions());
    routing = store.loadRouting();
    dns = store.loadDns();
    ruleSets
      ..clear()
      ..addAll(store.loadRuleSets());
    warnings
      ..clear()
      ..addAll(store.warnings);
    _ensureActiveProfile();
    store.warnings.clear();

    corePath = p.join(exeDirPath, 'core', 'sing-box.exe');
    mihomoPath = p.join(exeDirPath, 'core', 'mihomo.exe');
    helperPath = p.join(exeDirPath, '云梭助手.exe');
    core = CoreManager(
      corePath: corePath,
      logPath: p.join(store.logsDir.path, 'core.log'),
      workingDirectory: p.join(exeDirPath, 'core'),
    );
    core.logs.listen(_onCoreLog);
    core.states.listen((state) {
      if (state == CoreRuntimeState.failed && _connected) {
        _handleCoreLost(core.lastError ?? '核心进程异常退出');
      }
    });
    final mihomoWorkDir = Directory(p.join(store.runtimeDir.path, 'mihomo'));
    mihomoWorkDir.createSync(recursive: true);
    mihomo = CoreManager(
      corePath: mihomoPath,
      logPath: p.join(store.logsDir.path, 'mihomo.log'),
      workingDirectory: mihomoWorkDir.path,
      flavor: CoreFlavor.mihomo,
    );
    mihomo.logs.listen((line) {
      logs.add('mihomo: $line');
      if (logs.length > 400) logs.removeAt(0);
      _writeAppLog('mihomo: $line');
      _notifyLogSoon();
    });
    mihomo.states.listen((state) {
      if (state == CoreRuntimeState.failed && _connected && _usingMihomo) {
        _handleCoreLost(mihomo.lastError ?? 'mihomo 上游异常退出');
      }
    });
    subscriptionService = SubscriptionService();
    ruleSetService = RuleSetService();
    updateService = UpdateService();
    systemProxy = SystemProxyService(
      backupFile: File(
        p.join(store.runtimeDir.path, 'system_proxy_backup.json'),
      ),
    );
    helper = HelperClient(dataDir: dataDir, helperExePath: helperPath);
    if (AppPlatform.isAndroid) {
      settings.proxyMode = ProxyMode.tun;
      _androidEventsSub = androidVpn.events.listen(_onAndroidVpnEvent);
    } else {
      try {
        if (systemProxy.reconcileAtStartup()) {
          _addLog('已恢复上次异常退出遗留的系统代理设置');
        }
      } catch (e) {
        warnings.add('恢复系统代理失败：$e');
      }
      if (File(
        p.join(store.runtimeDir.path, 'killswitch_state.json'),
      ).existsSync()) {
        _killSwitchTripped = true;
        error ??= '检测到上次 Kill Switch 阻断状态，请重新连接或解除阻断';
      }
    }
    _loadLogTail();
    _initialized = true;
    statusMessage = _killSwitchTripped ? 'Kill Switch 已阻断' : '未连接';
    _addLog('云梭 已启动，数据目录：${dataDir.path}');
    notifyListeners();
    // Run slow subprocess / IPC probes after the first frame so first-launch
    // antivirus scanning of sing-box.exe never blocks showing the UI.
    if (AppPlatform.isAndroid) {
      unawaited(_syncAndroidInitialState());
    } else {
      unawaited(_loadCoreVersion());
      unawaited(_runDesktopStartupTasks());
    }
    _autoUpdateTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => _autoUpdateDueSubscriptions(),
    );
    _initialSubTimer = Timer(
      const Duration(seconds: 5),
      _autoUpdateDueSubscriptions,
    );
    _initialRuleSetTimer = Timer(
      const Duration(seconds: 2),
      () => unawaited(_prefetchMissingRuleSets()),
    );
    _updateTimer = Timer.periodic(const Duration(hours: 6), (_) {
      if (settings.autoCheckUpdates) {
        checkForUpdates(silent: true);
      }
    });
    if (settings.autoCheckUpdates) {
      _initialUpdateTimer = Timer(const Duration(seconds: 10), () {
        if (settings.autoCheckUpdates) checkForUpdates(silent: true);
      });
    }
  }

  Future<void> _syncAndroidInitialState() async {
    if (_disposed || _shuttingDown) return;
    try {
      final status = await androidVpn.getStatus();
      if (_disposed || _shuttingDown) return;
      final libboxVersion = status['libboxVersion']?.toString();
      if (libboxVersion != null && libboxVersion.isNotEmpty) {
        coreVersion = 'libbox $libboxVersion';
      }
      final running = status['running'] == true;
      if (running) {
        _connected = true;
        _connectedMode = ProxyMode.tun;
        _activeApiPort = settings.apiPort;
        statusMessage = '已连接（Android VPN）';
      }
      _safeNotify();
    } catch (_) {
      // Ignore bridge probe failures during startup.
    }
  }

  void _onAndroidVpnEvent(Map<String, dynamic> event) {
    if (_disposed || _shuttingDown) return;
    final type = event['type']?.toString();
    if (type == 'log') {
      final line = event['message']?.toString() ?? '';
      if (line.isNotEmpty) _onCoreLog(line);
      return;
    }
    if (type == 'state') {
      final running = event['running'] == true;
      final err = event['error']?.toString();
      if (running) {
        _connected = true;
        _connectedMode = ProxyMode.tun;
        error = null;
        statusMessage = '已连接（Android VPN）';
      } else {
        final wasConnected = _connected;
        _connected = false;
        _connectedMode = null;
        _activeApiPort = null;
        _activeApiSecret = null;
        if (err != null && err.isNotEmpty) {
          error = err;
          statusMessage = 'VPN 连接异常：$err';
          _addLog('Android VPN 停止：$err');
        } else if (wasConnected && !_busy) {
          statusMessage = '未连接';
          _addLog('Android VPN 已断开');
        }
      }
      _safeNotify();
    }
  }

  Future<void> _loadCoreVersion() async {
    if (_disposed || _shuttingDown) return;
    final version = await core.version();
    if (_disposed || _shuttingDown) return;
    coreVersion = version;
    _safeNotify();
  }

  Future<void> _reconcileHelperAtStartup() async {
    if (_disposed || _shuttingDown || !helper.hasSession) return;
    try {
      final existing = await helper.statusIfRunning();
      if (_disposed || _shuttingDown || existing == null) return;
      helperStatus = existing;
      if (existing.state == 'blocked') {
        _killSwitchTripped = true;
        error = existing.error ?? 'Kill Switch 已阻断外网';
        statusMessage = 'Kill Switch 已阻断';
        _safeNotify();
      } else if (!_connected) {
        await helper.stop();
      }
    } catch (e) {
      _addLog('检查残留 TUN 助手失败：$e');
    }
  }

  Future<void> _runDesktopStartupTasks() async {
    await _reconcileHelperAtStartup();
    if (_disposed ||
        _shuttingDown ||
        _connected ||
        _busy ||
        _killSwitchTripped ||
        !autoConnectOnStartup) {
      return;
    }
    if (!settings.launchAtStartup) return;
    if (settings.routingMode == RoutingMode.direct) return;
    final active = activeProfile;
    if (active == null || !active.enabled) return;
    if (!coreExists) return;
    if (settings.proxyMode == ProxyMode.tun && !helperExists) return;
    _addLog('开机自启已启用，正在自动连接节点：${active.displayName}');
    await connect();
  }

  void _ensureActiveProfile() {
    if (settings.activeProfileId != null &&
        profiles.any((p) => p.id == settings.activeProfileId)) {
      return;
    }
    final enabled = profiles.where((p) => p.enabled).toList();
    settings.activeProfileId = enabled.isNotEmpty
        ? enabled.first.id
        : (profiles.isNotEmpty ? profiles.first.id : null);
    store.saveSettings(settings);
  }

  void _loadLogTail() {
    for (final name in ['core.log', 'mihomo.log', 'mynet.log']) {
      final file = File(p.join(store.logsDir.path, name));
      if (!file.existsSync()) continue;
      try {
        final lines = file.readAsLinesSync();
        final start = lines.length > 120 ? lines.length - 120 : 0;
        for (var i = start; i < lines.length; i++) {
          logs.add(lines[i]);
        }
      } catch (_) {
        // Ignore unreadable logs.
      }
    }
    if (logs.length > 400) logs.removeRange(0, logs.length - 400);
  }

  void _onCoreLog(String line) {
    logs.add(line);
    if (logs.length > 400) logs.removeAt(0);
    _writeAppLog('core: $line');
    _notifyLogSoon();
  }

  void _addLog(String message) {
    final line =
        '[${DateTime.now().toIso8601String()}] ${LogRedactor.redact(message)}';
    logs.add(line);
    if (logs.length > 400) logs.removeAt(0);
    _writeAppLog(line);
    _notifyLogSoon();
  }

  void _writeAppLog(String message) {
    try {
      final file = File(p.join(store.logsDir.path, 'mynet.log'));
      file.writeAsStringSync(
        '${LogRedactor.redact(message)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Logging must not break the UI.
    }
  }

  void _notifyLogSoon() {
    if (_logNotifyTimer != null) return;
    _logNotifyTimer = Timer(const Duration(milliseconds: 150), () {
      _logNotifyTimer = null;
      _safeNotify();
    });
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _androidEventsSub?.cancel();
    _heartbeatTimer?.cancel();
    _autoUpdateTimer?.cancel();
    _initialSubTimer?.cancel();
    _initialRuleSetTimer?.cancel();
    _initialUpdateTimer?.cancel();
    _updateTimer?.cancel();
    _logNotifyTimer?.cancel();
    super.dispose();
  }

  void _markConfigDirty() {
    if (_connected) {
      _configDirty = true;
      _safeNotify();
    }
  }

  Future<void> toggleConnection() async {
    if (_busy) return;
    if (_connected) {
      await disconnect();
    } else {
      await connect();
    }
  }

  Future<void> reconnect() async {
    if (_busy) return;
    await connect();
  }

  Future<void> selectProfile(String id) async {
    if (!profiles.any((p) => p.id == id)) return;
    if (settings.activeProfileId == id) return;
    settings.activeProfileId = id;
    store.saveSettings(settings);
    _safeNotify();
    if (_connected) await connect();
  }

  Future<void> setRoutingMode(
    RoutingMode mode, {
    bool forceReconnect = false,
    bool connectIfDisconnected = false,
    String? sourceLabel,
  }) async {
    if (_shuttingDown || !_initialized) return;
    if (_busy) {
      _pendingRoutingMode = mode;
      _pendingRoutingForceReconnect =
          _pendingRoutingForceReconnect || forceReconnect;
      _pendingRoutingConnectIfDisconnected =
          _pendingRoutingConnectIfDisconnected || connectIfDisconnected;
      _pendingRoutingSource = sourceLabel ?? _pendingRoutingSource;
      return;
    }
    final changed = settings.routingMode != mode;
    if (changed) {
      settings.routingMode = mode;
      store.saveSettings(settings);
    }
    if (sourceLabel != null) {
      _addLog('通过$sourceLabel切换路由模式：${_routingModeLabel(mode)}');
    }
    if (changed || sourceLabel != null) {
      _safeNotify();
    }
    if (_connected) {
      if (changed || forceReconnect || _configDirty) {
        await connect();
      }
    } else if (connectIfDisconnected && _canAutoConnectForMode(mode)) {
      await connect();
    }
  }

  Future<void> switchRoutingModeByHotkey(RoutingMode mode) {
    return setRoutingMode(
      mode,
      forceReconnect: true,
      connectIfDisconnected: true,
      sourceLabel: '快捷键',
    );
  }

  bool _canAutoConnectForMode(RoutingMode mode) {
    if (!AppPlatform.isAndroid) {
      if (!coreExists) return false;
      if (settings.proxyMode == ProxyMode.tun && !helperExists) return false;
    }
    if (mode == RoutingMode.direct) return true;
    final active = activeProfile;
    return active != null && active.enabled;
  }

  static String _routingModeLabel(RoutingMode mode) {
    return switch (mode) {
      RoutingMode.rule => '规则',
      RoutingMode.global => '全局',
      RoutingMode.direct => '直连',
    };
  }

  void _drainPendingRoutingMode() {
    final pendingMode = _pendingRoutingMode;
    if (pendingMode == null || _shuttingDown || _disposed) return;
    final force = _pendingRoutingForceReconnect;
    final connectIfOff = _pendingRoutingConnectIfDisconnected;
    final source = _pendingRoutingSource;
    _pendingRoutingMode = null;
    _pendingRoutingForceReconnect = false;
    _pendingRoutingConnectIfDisconnected = false;
    _pendingRoutingSource = null;
    unawaited(
      setRoutingMode(
        pendingMode,
        forceReconnect: force,
        connectIfDisconnected: connectIfOff,
        sourceLabel: source,
      ),
    );
  }

  @visibleForTesting
  void debugSetStateForTest({
    bool? connected,
    bool? busy,
    ProxyMode? connectedMode,
    bool drainPending = false,
  }) {
    if (connected != null) _connected = connected;
    if (busy != null) _busy = busy;
    if (connectedMode != null) _connectedMode = connectedMode;
    if (drainPending) _drainPendingRoutingMode();
  }

  Future<void> setProxyMode(ProxyMode mode) async {
    if (settings.proxyMode == mode) return;
    settings.proxyMode = mode;
    store.saveSettings(settings);
    _safeNotify();
    if (_connected) await connect();
  }

  Future<void> updateBaseSettings({
    int? mixedPort,
    int? apiPort,
    String? logLevel,
    String? systemProxyBypass,
    bool? closeToTray,
    bool? killSwitch,
    bool? autoCheckUpdates,
    String? updateManifestUrl,
  }) async {
    if (mixedPort != null) settings.mixedPort = mixedPort;
    if (apiPort != null) settings.apiPort = apiPort;
    if (logLevel != null) settings.logLevel = logLevel;
    if (systemProxyBypass != null) {
      settings.systemProxyBypass = systemProxyBypass;
    }
    if (closeToTray != null) settings.closeToTray = closeToTray;
    if (killSwitch != null) settings.killSwitch = killSwitch;
    if (autoCheckUpdates != null) {
      settings.autoCheckUpdates = autoCheckUpdates;
    }
    if (updateManifestUrl != null) {
      settings.updateManifestUrl = updateManifestUrl;
    }
    store.saveSettings(settings);
    _markConfigDirty();
    _safeNotify();
  }

  Future<void> updateTunSettings(TunSettings tun) async {
    settings.tun = tun.copy();
    store.saveSettings(settings);
    _markConfigDirty();
    _safeNotify();
  }

  Future<void> setLaunchAtStartup(bool value) async {
    try {
      final handle = _launchAtLogin ??=
          LaunchAtLogin.createWithIdAndDisplayName('dev.mynet.app', '云梭');
      if (handle == null) {
        throw StateError('当前环境不支持开机启动设置');
      }
      handle.setProgram(Platform.resolvedExecutable, const ['--minimized']);
      final ok = value ? handle.enable() : handle.disable();
      if (!ok) throw StateError('无法写入开机启动项');
      settings.launchAtStartup = value;
      store.saveSettings(settings);
      _safeNotify();
    } catch (e) {
      throw StateError('设置开机启动失败：$e');
    }
  }

  Future<List<HotkeyAction>> updateRoutingHotkeys(
    RoutingHotkeys hotkeys,
  ) async {
    settings.routingHotkeys = hotkeys.copy();
    store.saveSettings(settings);
    List<HotkeyAction> failed = const [];
    final sync = onSyncHotkeys;
    if (sync != null) {
      failed = await sync(settings.routingHotkeys);
      if (failed.isNotEmpty) {
        final names = failed
            .map((a) => '${_hotkeyActionLabel(a)}(${hotkeys.forAction(a)})')
            .join('、');
        _addLog('部分全局快捷键注册失败（可能与其他软件冲突）：$names');
      } else {
        _addLog('全局快捷键已更新');
      }
    }
    _safeNotify();
    return failed;
  }

  Future<void> toggleConnectionByHotkey() async {
    if (_busy || _shuttingDown || !_initialized) return;
    _addLog(_connected ? '通过快捷键断开连接' : '通过快捷键连接代理');
    await toggleConnection();
  }

  static String _hotkeyActionLabel(HotkeyAction action) {
    return switch (action) {
      HotkeyAction.toggleConnection => '连接/断开',
      HotkeyAction.rule => '规则模式',
      HotkeyAction.global => '全局模式',
      HotkeyAction.direct => '直连模式',
    };
  }

  Future<void> updateAndroidExcludePackages(List<String> packages) async {
    settings.androidExcludePackages = List<String>.from(packages);
    store.saveSettings(settings);
    _markConfigDirty();
    _safeNotify();
  }

  Future<void> updateDnsConfig(DnsConfig config) async {
    dns = config;
    store.saveDns(dns);
    _markConfigDirty();
    _safeNotify();
  }

  /// Flushes Windows system DNS cache (`ipconfig /flushdns`) and, when
  /// connected, sing-box's in-memory DNS / fake-ip cache via Clash API.
  Future<String> flushDns() async {
    var systemFlushed = false;
    String? systemError;
    if (Platform.isWindows) {
      try {
        final result = await Process.run(
          'ipconfig',
          const ['/flushdns'],
          runInShell: false,
        ).timeout(const Duration(seconds: 8));
        if (result.exitCode == 0) {
          systemFlushed = true;
        } else {
          systemError = 'ipconfig 退出码 ${result.exitCode}';
        }
      } catch (e) {
        systemError = '$e';
      }
    }

    var coreFlushed = false;
    final port = _activeApiPort;
    final secret = _activeApiSecret;
    if (_connected && port != null && secret != null && secret.isNotEmpty) {
      final client = ClashApiClient(port: port, secret: secret);
      coreFlushed = await client.flushDnsCache();
    }

    if (Platform.isWindows) {
      if (!systemFlushed && !coreFlushed) {
        final detail = systemError ?? '无法执行 DNS 刷新';
        _addLog('刷新 DNS 失败：$detail');
        throw StateError('刷新 DNS 失败：$detail');
      }
      final message = systemFlushed && coreFlushed
          ? '已刷新 Windows 系统 DNS 与核心 DNS 缓存'
          : (systemFlushed
                ? '已刷新 Windows 系统 DNS 缓存'
                : '已刷新核心 DNS 缓存（系统 DNS 刷新失败：$systemError）');
      _addLog(message);
      return message;
    }

    if (coreFlushed) {
      const message = '已刷新核心 DNS 缓存';
      _addLog(message);
      return message;
    }
    if (!_connected) {
      return '当前未连接，无需刷新核心 DNS 缓存';
    }
    throw StateError('刷新核心 DNS 缓存失败');
  }

  Future<ShareLinkImportResult> importShareLinks(String input) async {
    final parsed = const SubscriptionContentParser().parseText(input);
    final existing = profiles.map((p) => p.sourceKey).toSet();
    final added = <ProxyProfile>[];
    for (final item in parsed.profiles) {
      if (existing.add(item.sourceKey)) {
        profiles.add(item);
        added.add(item);
      } else {
        parsed.issues.add(ImportIssue('节点已存在：${item.displayName}'));
      }
    }
    parsed.profiles
      ..clear()
      ..addAll(added);
    if (settings.activeProfileId == null && profiles.isNotEmpty) {
      settings.activeProfileId = profiles.first.id;
    }
    store.saveProfiles(profiles);
    store.saveSettings(settings);
    if (added.isNotEmpty) {
      _addLog('通过分享链接导入了 ${added.length} 个节点');
      _markConfigDirty();
    }
    _safeNotify();
    return parsed;
  }

  Future<void> deleteProfile(String id) async {
    profiles.removeWhere((p) => p.id == id);
    _ensureActiveProfile();
    store.saveProfiles(profiles);
    store.saveSettings(settings);
    _addLog('已删除节点');
    _markConfigDirty();
    _safeNotify();
  }

  Future<void> toggleProfileFavorite(String id) async {
    for (final profile in profiles) {
      if (profile.id == id) {
        profile.favorite = !profile.favorite;
        break;
      }
    }
    store.saveProfiles(profiles);
    _safeNotify();
  }

  /// Adds a subscription and tries its first update.
  ///
  /// Returns true when the initial fetch succeeded. A failed fetch keeps the
  /// subscription with `lastError` set so it can be retried from the list.
  Future<bool> addSubscription({
    required String name,
    required String url,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw const SubscriptionException('订阅地址必须是 http 或 https URL');
    }
    final subscription = Subscription(
      name: name.trim().isEmpty ? uri.host : name.trim(),
      url: url.trim(),
    );
    subscriptions.add(subscription);
    store.saveSubscriptions(subscriptions);
    _safeNotify();
    try {
      await updateSubscription(subscription.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateSubscription(String id, {bool silent = false}) async {
    if (_busy) return;
    final subscription = subscriptions.firstWhere(
      (s) => s.id == id,
      orElse: () => throw const SubscriptionException('订阅不存在'),
    );
    _busy = true;
    if (!silent) {
      statusMessage = '正在更新订阅…';
      _safeNotify();
    }
    final wasUpdatingLabel = statusMessage == '正在更新订阅…';
    try {
      final fetched = await subscriptionService.fetch(subscription);
      final merged = subscriptionService.merge(
        profiles,
        fetched.profiles,
        subscription,
      );
      profiles
        ..clear()
        ..addAll(merged);
      final count = merged
          .where((p) => p.subscriptionId == subscription.id)
          .length;
      subscription
        ..lastSuccessAt = DateTime.now().toUtc().toIso8601String()
        ..lastError = null
        ..nodeCount = count;
      _ensureActiveProfile();
      store.saveProfiles(profiles);
      store.saveSubscriptions(subscriptions);
      store.saveSettings(settings);
      if (fetched.issues.isNotEmpty) {
        subscription.lastError =
            '已导入，跳过 ${fetched.issues.length} 项：${fetched.issues.first.message}';
      }
      _addLog('订阅「${subscription.name}」已更新，共 $count 个节点');
      _markConfigDirty();
    } catch (e) {
      subscription.lastError = e.toString();
      store.saveSubscriptions(subscriptions);
      _addLog('订阅「${subscription.name}」更新失败：$e');
      rethrow;
    } finally {
      _busy = false;
      if (wasUpdatingLabel) {
        statusMessage = _connected
            ? (settings.proxyMode == ProxyMode.tun
                  ? '已连接（TUN 模式）'
                  : '已连接（系统代理）')
            : '未连接';
      }
      _safeNotify();
    }
  }

  Future<void> deleteSubscription(String id) async {
    subscriptions.removeWhere((s) => s.id == id);
    profiles.removeWhere((p) => p.subscriptionId == id);
    _ensureActiveProfile();
    store.saveSubscriptions(subscriptions);
    store.saveProfiles(profiles);
    store.saveSettings(settings);
    _addLog('已删除订阅及其节点');
    _markConfigDirty();
    _safeNotify();
  }

  Future<void> toggleSubscriptionAutoUpdate(String id, bool value) async {
    for (final subscription in subscriptions) {
      if (subscription.id == id) {
        subscription.autoUpdate = value;
        break;
      }
    }
    store.saveSubscriptions(subscriptions);
    _safeNotify();
  }

  Future<void> _autoUpdateDueSubscriptions() async {
    if (_autoUpdating || _shuttingDown || !_initialized) return;
    _autoUpdating = true;
    try {
      final now = DateTime.now();
      for (final sub in List<Subscription>.from(subscriptions)) {
        if (!sub.isDue(now)) continue;
        try {
          await updateSubscription(sub.id, silent: true);
        } catch (_) {
          // The error is stored on the subscription and in the log.
        }
      }
    } finally {
      _autoUpdating = false;
    }
  }

  void _applyRoutingChange() {
    store.saveRouting(routing);
    _markConfigDirty();
    _safeNotify();
    if (_connected &&
        settings.routingMode == RoutingMode.rule &&
        !_busy &&
        !_shuttingDown) {
      _addLog('路由规则已更新，正在重新连接以应用更改');
      unawaited(connect());
    }
  }

  void addRule(RuleKind kind, String value, RouteAction action) {
    final newRule = RoutingRule(
      kind: kind,
      value: value.trim(),
      action: action,
    );
    if (kind == RuleKind.ruleSet) {
      routing.rules.add(newRule);
    } else {
      final firstRuleSetIndex = routing.rules.indexWhere(
        (r) => r.kind == RuleKind.ruleSet,
      );
      if (firstRuleSetIndex >= 0) {
        routing.rules.insert(firstRuleSetIndex, newRule);
      } else {
        routing.rules.add(newRule);
      }
    }
    _applyRoutingChange();
  }

  void deleteRule(String id) {
    routing.rules.removeWhere((r) => r.id == id);
    _applyRoutingChange();
  }

  void updateRuleEnabled(String id, bool enabled) {
    for (final rule in routing.rules) {
      if (rule.id == id) {
        rule.enabled = enabled;
        break;
      }
    }
    _applyRoutingChange();
  }

  void moveRule(String id, int delta) {
    final index = routing.rules.indexWhere((r) => r.id == id);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= routing.rules.length) return;
    final rule = routing.rules.removeAt(index);
    routing.rules.insert(target, rule);
    _applyRoutingChange();
  }

  RuleSetEntry? findRuleSet(String id) {
    for (final entry in ruleSets) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  Future<void> addRuleSet({
    required String name,
    required String url,
    String sha256 = '',
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw const RuleSetException('规则集地址必须是 http 或 https URL');
    }
    final entry = RuleSetEntry(
      name: name.trim().isEmpty ? uri.host : name.trim(),
      url: url.trim(),
      sha256: sha256.trim(),
    );
    ruleSets.add(entry);
    store.saveRuleSets(ruleSets);
    _safeNotify();
    await updateRuleSet(entry.id);
  }

  Future<void> updateRuleSet(String id) async {
    if (_busy) return;
    final entry = findRuleSet(id);
    if (entry == null) throw const RuleSetException('规则集不存在');
    _busy = true;
    statusMessage = '正在更新规则集…';
    _safeNotify();
    try {
      await ruleSetService.update(entry, ruleSetsDir: store.ruleSetsDir);
      store.saveRuleSets(ruleSets);
      _addLog('规则集「${entry.name}」已更新');
      _markConfigDirty();
    } catch (e) {
      store.saveRuleSets(ruleSets);
      _addLog('规则集「${entry.name}」更新失败：$e');
      rethrow;
    } finally {
      _busy = false;
      statusMessage = _connected
          ? (settings.proxyMode == ProxyMode.tun ? '已连接（TUN 模式）' : '已连接（系统代理）')
          : '未连接';
      _safeNotify();
    }
  }

  Future<void> deleteRuleSet(String id) async {
    ruleSets.removeWhere((e) => e.id == id);
    final removedRules = routing.rules
        .where((r) => r.value.split(',').map((e) => e.trim()).contains(id))
        .toList();
    routing.rules.removeWhere((r) => removedRules.contains(r));
    for (final suffix in ['.srs', '.json']) {
      final file = File(p.join(store.ruleSetsDir.path, '$id$suffix'));
      if (file.existsSync()) file.deleteSync();
    }
    store.saveRuleSets(ruleSets);
    store.saveRouting(routing);
    _addLog('已删除规则集');
    _markConfigDirty();
    _safeNotify();
    if (_connected &&
        settings.routingMode == RoutingMode.rule &&
        !_busy &&
        !_shuttingDown) {
      unawaited(connect());
    }
  }

  Future<void> toggleRuleSetEnabled(String id, bool value) async {
    final entry = findRuleSet(id);
    if (entry == null) return;
    entry.enabled = value;
    store.saveRuleSets(ruleSets);
    _markConfigDirty();
    _safeNotify();
    if (_connected &&
        settings.routingMode == RoutingMode.rule &&
        !_busy &&
        !_shuttingDown) {
      unawaited(connect());
    }
  }

  List<RuleSetEntry> _missingRequiredRuleSets() {
    final referencedIds = <String>{};
    for (final rule in routing.rules) {
      if (!rule.enabled || rule.kind != RuleKind.ruleSet) continue;
      for (final raw in rule.value.split(',')) {
        final tag = raw.trim();
        if (tag.isNotEmpty) referencedIds.add(tag);
      }
    }
    if (referencedIds.isEmpty) return const [];
    final missing = <RuleSetEntry>[];
    for (final entry in ruleSets) {
      if (!referencedIds.contains(entry.id) || !entry.enabled) continue;
      final file = File(p.join(store.ruleSetsDir.path, entry.fileName));
      if (!file.existsSync()) missing.add(entry);
    }
    return missing;
  }

  Future<void> _downloadRuleSetWithFallback(RuleSetEntry entry) async {
    try {
      await ruleSetService.update(entry, ruleSetsDir: store.ruleSetsDir);
      return;
    } catch (firstError) {
      RuleSetPreset? matchedPreset;
      for (final preset in defaultRuleSetPresets) {
        if (preset.name == entry.name || preset.id == entry.name) {
          matchedPreset = preset;
          break;
        }
      }
      if (matchedPreset == null) rethrow;
      final originalUrl = entry.url;
      Object lastError = firstError;
      for (final mirror in const [
        RuleSetMirrorSource.metaCubeXGhProxy,
        RuleSetMirrorSource.sagerNetCdn,
        RuleSetMirrorSource.sagerNetGhProxy,
      ]) {
        final fallbackUrl = matchedPreset.buildUrl(mirror);
        if (fallbackUrl == originalUrl) continue;
        entry.url = fallbackUrl;
        try {
          await ruleSetService.update(entry, ruleSetsDir: store.ruleSetsDir);
          return;
        } catch (err) {
          lastError = err;
        }
      }
      entry.url = originalUrl;
      throw lastError;
    }
  }

  Future<void> _ensureRequiredRuleSetsDownloaded({bool silent = false}) async {
    final inflight = _ensuringRuleSetsFuture;
    if (inflight != null) {
      await inflight;
    }
    final missing = _missingRequiredRuleSets();
    if (missing.isEmpty) return;
    final task = () async {
      for (final entry in missing) {
        if (_shuttingDown || _disposed) break;
        final file = File(p.join(store.ruleSetsDir.path, entry.fileName));
        if (file.existsSync()) continue;
        if (!silent) {
          statusMessage = '正在下载规则集：${entry.name}…';
          _safeNotify();
        }
        try {
          await _downloadRuleSetWithFallback(entry);
          if (_shuttingDown || _disposed) break;
          store.saveRuleSets(ruleSets);
          _addLog('已自动下载规则集：${entry.name}');
        } catch (e) {
          if (_shuttingDown || _disposed) break;
          store.saveRuleSets(ruleSets);
          _addLog('规则集「${entry.name}」自动下载失败：$e');
          if (!silent) rethrow;
        }
      }
    }();
    _ensuringRuleSetsFuture = task;
    try {
      await task;
    } finally {
      if (identical(_ensuringRuleSetsFuture, task)) {
        _ensuringRuleSetsFuture = null;
      }
    }
  }

  Future<void> _prefetchMissingRuleSets() async {
    if (_disposed || _shuttingDown || _busy) return;
    await _ensureRequiredRuleSetsDownloaded(silent: true);
  }

  Future<void> testLatency(String profileId) async {
    if (_busy || latencyBusy || _shuttingDown) return;
    ProxyProfile? profile;
    for (final entry in profiles) {
      if (entry.id == profileId) {
        profile = entry;
        break;
      }
    }
    if (profile == null || !profile.enabled) return;
    if (AppPlatform.isAndroid &&
        (!_connected ||
            profile.id != settings.activeProfileId ||
            settings.routingMode == RoutingMode.direct)) {
      _addLog('Android 端请先连接节点后再测速（仅支持对当前已连接节点测速）');
      return;
    }
    latencyTesting.add(profileId);
    latencyResults.remove(profileId);
    _safeNotify();
    try {
      latencyResults[profileId] = await _measureLatencyFor(profile);
    } catch (_) {
      latencyResults[profileId] = null;
    } finally {
      latencyTesting.remove(profileId);
      _safeNotify();
    }
  }

  static const int _latencyBatchConcurrency = 6;

  Future<void> testAllLatencies() async {
    if (_busy || latencyBusy || _shuttingDown) return;
    if (AppPlatform.isAndroid) {
      final active = activeProfile;
      if (_connected &&
          active != null &&
          active.enabled &&
          settings.routingMode != RoutingMode.direct) {
        await testLatency(active.id);
      } else {
        _addLog('Android 端请先连接节点后再测速（仅支持对当前已连接节点测速）');
      }
      return;
    }
    final enabled = profiles.where((entry) => entry.enabled).toList();
    if (enabled.isEmpty) return;
    _latencyBatchRunning = true;
    _safeNotify();
    try {
      final canReuseActive =
          _connected &&
          settings.routingMode != RoutingMode.direct &&
          _activeApiPort != null &&
          _activeApiSecret != null;
      final nativeBatch = <ProxyProfile>[];
      final individual = <ProxyProfile>[];
      ProxyProfile? activeDirect;
      for (final profile in enabled) {
        if (canReuseActive && profile.id == settings.activeProfileId) {
          activeDirect = profile;
        } else if (profile.protocol == ProxyProtocol.ssr ||
            profile.protocol == ProxyProtocol.hysteria1) {
          individual.add(profile);
        } else {
          nativeBatch.add(profile);
        }
      }

      if (activeDirect != null && !_shuttingDown) {
        await _runSingleLatency(activeDirect);
      }

      if (nativeBatch.isNotEmpty && !_shuttingDown) {
        final batchOk = await _measureNativeBatch(nativeBatch);
        if (!batchOk) {
          for (final profile in nativeBatch) {
            if (_shuttingDown) break;
            await _runSingleLatency(profile);
          }
        }
      }

      for (final profile in individual) {
        if (_shuttingDown) break;
        await _runSingleLatency(profile);
      }
    } finally {
      _latencyBatchRunning = false;
      _safeNotify();
    }
  }

  Future<void> _runSingleLatency(ProxyProfile profile) async {
    latencyTesting.add(profile.id);
    latencyResults.remove(profile.id);
    _safeNotify();
    try {
      latencyResults[profile.id] = await _measureLatencyFor(profile);
    } catch (_) {
      latencyResults[profile.id] = null;
    } finally {
      latencyTesting.remove(profile.id);
      _safeNotify();
    }
  }

  /// Starts one temporary sing-box process containing all native profiles and
  /// queries their Clash API `/proxies/<tag>/delay` endpoints concurrently.
  /// Returns false if the combined config could not be validated or started so
  /// the caller can fall back to per-profile testing.
  Future<bool> _measureNativeBatch(List<ProxyProfile> batch) async {
    if (!File(corePath).existsSync()) return false;
    final mixedPort = await _allocateFreePort();
    final apiPort = await _allocateFreePort();
    final secret = newSecret(24);
    final singBoxFile = File(
      p.join(store.runtimeDir.path, 'latency-batch-singbox.json'),
    );
    CoreManager? tempSingBox;
    try {
      final probe = const ConfigCompiler().compileLatencyProbe(
        profiles: batch,
        dns: dns,
        mixedPort: mixedPort,
        apiPort: apiPort,
        apiSecret: secret,
      );
      singBoxFile.writeAsStringSync(probe.compiled.json, flush: true);
      tempSingBox = CoreManager(
        corePath: corePath,
        logPath: p.join(store.logsDir.path, 'latency-core.log'),
        workingDirectory: p.join(exeDirPath, 'core'),
      );
      final check = await tempSingBox.checkConfig(singBoxFile.path);
      if (!check.ok) return false;
      final started = await tempSingBox.start(
        configPath: singBoxFile.path,
        apiPort: apiPort,
        apiSecret: secret,
        timeout: const Duration(seconds: 10),
      );
      if (!started) return false;

      final api = ClashApiClient(port: apiPort, secret: secret);
      final entries = probe.tagByProfileId.entries.toList();
      var cursor = 0;
      final workerCount = entries.length < _latencyBatchConcurrency
          ? entries.length
          : _latencyBatchConcurrency;

      Future<void> worker() async {
        while (!_shuttingDown) {
          if (cursor >= entries.length) return;
          final current = entries[cursor++];
          final profileId = current.key;
          final tag = current.value;
          latencyTesting.add(profileId);
          latencyResults.remove(profileId);
          _safeNotify();
          try {
            latencyResults[profileId] = await api.delay(
              proxyTag: tag,
              url: _latencyTestUrl,
              timeoutMs: _latencyTimeoutMs,
            );
          } catch (_) {
            latencyResults[profileId] = null;
          } finally {
            latencyTesting.remove(profileId);
            _safeNotify();
          }
        }
      }

      await Future.wait(List.generate(workerCount, (_) => worker()));
      return true;
    } catch (_) {
      return false;
    } finally {
      try {
        await tempSingBox?.dispose();
      } catch (_) {}
      try {
        if (singBoxFile.existsSync()) singBoxFile.deleteSync();
      } catch (_) {}
    }
  }

  Future<int?> _measureLatencyFor(ProxyProfile profile) async {
    if (_connected &&
        profile.id == settings.activeProfileId &&
        settings.routingMode != RoutingMode.direct &&
        _activeApiPort != null &&
        _activeApiSecret != null) {
      return ClashApiClient(
        port: _activeApiPort!,
        secret: _activeApiSecret!,
      ).delay(
        proxyTag: 'proxy',
        url: _latencyTestUrl,
        timeoutMs: _latencyTimeoutMs,
      );
    }
    return _measureInTempSession(profile);
  }

  Future<int?> _measureInTempSession(ProxyProfile profile) async {
    final needsMihomo =
        profile.protocol == ProxyProtocol.ssr ||
        profile.protocol == ProxyProtocol.hysteria1;
    final mixedPort = await _allocateFreePort();
    final apiPort = await _allocateFreePort();
    final secret = newSecret(24);
    int? upstreamPort;
    int? mihomoApiPort;
    String? mihomoSecret;
    File? mihomoFile;
    final singBoxFile = File(
      p.join(store.runtimeDir.path, 'latency-singbox.json'),
    );
    CoreManager? tempSingBox;
    CoreManager? tempMihomo;
    try {
      if (needsMihomo) {
        if (!File(mihomoPath).existsSync()) return null;
        upstreamPort = await _allocateFreePort();
        mihomoApiPort = await _allocateFreePort();
        mihomoSecret = newSecret(24);
        final config = const MihomoConfigCompiler().compile(
          profile: profile,
          mixedPort: upstreamPort,
          apiPort: mihomoApiPort,
          apiSecret: mihomoSecret,
        );
        mihomoFile = File(p.join(store.runtimeDir.path, 'latency-mihomo.json'));
        mihomoFile.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(config),
          flush: true,
        );
      }
      final settings = AppSettings(
        activeProfileId: profile.id,
        routingMode: RoutingMode.global,
        proxyMode: ProxyMode.systemProxy,
        mixedPort: mixedPort,
        apiPort: apiPort,
        logLevel: 'error',
      );
      final compiled = const ConfigCompiler().compile(
        settings: settings,
        profiles: profiles,
        routing: RoutingConfig(),
        dns: dns,
        apiSecret: secret,
        upstreamPort: upstreamPort,
        ruleSets: const [],
        ruleSetsDirectory: p.join(dataDir.path, 'rule-sets'),
      );
      singBoxFile.writeAsStringSync(compiled.json, flush: true);
      tempSingBox = CoreManager(
        corePath: corePath,
        logPath: p.join(store.logsDir.path, 'latency-core.log'),
        workingDirectory: p.join(exeDirPath, 'core'),
      );
      final check = await tempSingBox.checkConfig(singBoxFile.path);
      if (!check.ok) return null;
      if (needsMihomo) {
        tempMihomo = CoreManager(
          corePath: mihomoPath,
          logPath: p.join(store.logsDir.path, 'latency-mihomo.log'),
          workingDirectory: p.join(store.runtimeDir.path, 'mihomo'),
          flavor: CoreFlavor.mihomo,
        );
        final mihomoCheck = await tempMihomo.checkConfig(mihomoFile!.path);
        if (!mihomoCheck.ok) return null;
        final startedMihomo = await tempMihomo.start(
          configPath: mihomoFile.path,
          apiPort: mihomoApiPort!,
          apiSecret: mihomoSecret!,
          timeout: const Duration(seconds: 10),
        );
        if (!startedMihomo) return null;
      }
      final started = await tempSingBox.start(
        configPath: singBoxFile.path,
        apiPort: apiPort,
        apiSecret: secret,
        timeout: const Duration(seconds: 10),
      );
      if (!started) return null;
      return await ClashApiClient(port: apiPort, secret: secret).delay(
        proxyTag: 'proxy',
        url: _latencyTestUrl,
        timeoutMs: _latencyTimeoutMs,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await tempSingBox?.dispose();
      } catch (_) {}
      try {
        await tempMihomo?.dispose();
      } catch (_) {}
      try {
        if (singBoxFile.existsSync()) singBoxFile.deleteSync();
      } catch (_) {}
      try {
        if (mihomoFile != null && mihomoFile.existsSync()) {
          mihomoFile.deleteSync();
        }
      } catch (_) {}
    }
  }

  Future<void> connect() async {
    if (_busy || _shuttingDown || !_initialized) return;
    _busy = true;
    error = null;
    statusMessage = '正在准备代理…';
    _safeNotify();
    try {
      if (AppPlatform.isAndroid) {
        await _connectAndroid();
        return;
      }
      if (!File(corePath).existsSync()) {
        throw ConfigCompileException('找不到 sing-box 核心：$corePath');
      }
      if (settings.routingMode == RoutingMode.rule) {
        await _ensureRequiredRuleSetsDownloaded();
      }
      final reuseHelper =
          _connected &&
          _connectedMode == ProxyMode.tun &&
          settings.proxyMode == ProxyMode.tun &&
          helper.hasSession;
      if (reuseHelper) {
        _heartbeatTimer?.cancel();
        if (mihomo.state != CoreRuntimeState.stopped) {
          try {
            await mihomo.stop();
          } catch (e) {
            _addLog('停止 mihomo 上游失败：$e');
          }
        }
        _usingMihomo = false;
        _activeApiPort = null;
        _activeApiSecret = null;
      } else if (_connected) {
        await _disconnectActive(notify: false);
      } else {
        await _safeStopResidual();
      }
      final active = activeProfile;
      final needsMihomo =
          active != null &&
          settings.routingMode != RoutingMode.direct &&
          (active.protocol == ProxyProtocol.ssr ||
              active.protocol == ProxyProtocol.hysteria1);
      var effectiveDns = dns;
      final tunExcludes = <String>[];
      int? upstreamPort;
      _MihomoCandidate? mihomoCandidate;
      if (needsMihomo) {
        if (!File(mihomoPath).existsSync()) {
          throw ConfigCompileException('当前节点需要 mihomo 辅助核心，但找不到：$mihomoPath');
        }
        String? serverOverride;
        if (settings.proxyMode == ProxyMode.tun) {
          final serverAddresses = await _resolveHostIps(active.server);
          if (serverAddresses.isEmpty) {
            throw ConfigCompileException('无法解析节点服务器：${active.server}');
          }
          serverOverride = serverAddresses.first;
          tunExcludes.addAll(serverAddresses);
          if (_isIpLiteral(effectiveDns.remoteServer)) {
            tunExcludes.add(effectiveDns.remoteServer);
          } else {
            final dnsAddresses = await _resolveHostIps(
              effectiveDns.remoteServer,
            );
            if (dnsAddresses.isEmpty) {
              throw ConfigCompileException(
                '无法解析远程 DNS 服务器：${effectiveDns.remoteServer}',
              );
            }
            effectiveDns = effectiveDns.copyWith(
              remoteServer: dnsAddresses.first,
            );
            tunExcludes.addAll(dnsAddresses);
          }
        }
        upstreamPort = await _allocateFreePort();
        final mihomoApiPort = await _allocateFreePort();
        final mihomoSecret = newSecret(24);
        final mihomoConfig = const MihomoConfigCompiler().compile(
          profile: active,
          mixedPort: upstreamPort,
          apiPort: mihomoApiPort,
          apiSecret: mihomoSecret,
          serverAddressOverride: serverOverride,
        );
        final encoded = const JsonEncoder.withIndent('  ')
            .convert(mihomoConfig);
        final mihomoCandidateFile = File(
          p.join(store.runtimeDir.path, 'mihomo.candidate.json'),
        );
        mihomoCandidateFile.writeAsStringSync(encoded, flush: true);
        final mihomoCheck = await mihomo.checkConfig(mihomoCandidateFile.path);
        if (!mihomoCheck.ok) {
          throw ConfigCompileException(
            mihomoCheck.output.isEmpty
                ? 'mihomo 配置校验失败'
                : 'mihomo 配置校验失败：${mihomoCheck.output}',
          );
        }
        mihomoCandidate = _MihomoCandidate(
          configJson: encoded,
          mixedPort: upstreamPort,
          apiPort: mihomoApiPort,
          secret: mihomoSecret,
        );
      }
      final secret = newSecret(24);
      final compiled = const ConfigCompiler().compile(
        settings: settings,
        profiles: profiles,
        routing: routing,
        dns: effectiveDns,
        apiSecret: secret,
        upstreamPort: upstreamPort,
        ruleSets: ruleSets,
        ruleSetsDirectory: p.join(dataDir.path, 'rule-sets'),
        tunExcludeAddresses: tunExcludes,
      );
      final runtime = store.runtimeDir;
      runtime.createSync(recursive: true);
      final candidateFile = File(
        p.join(runtime.path, 'sing-box.candidate.json'),
      );
      final configFile = File(p.join(runtime.path, 'sing-box.json'));
      candidateFile.writeAsStringSync(compiled.json, flush: true);
      final check = await core.checkConfig(candidateFile.path);
      if (!check.ok) {
        throw ConfigCompileException(
          check.output.isEmpty
              ? 'sing-box 配置校验失败'
              : 'sing-box 配置校验失败：${check.output}',
        );
      }
      _atomicWrite(configFile, compiled.json);
      if (mihomoCandidate != null) {
        final mihomoFile = File(p.join(runtime.path, 'mihomo.json'));
        _atomicWrite(mihomoFile, mihomoCandidate.configJson);
        await _startMihomo(
          mihomoFile,
          mihomoCandidate.apiPort,
          mihomoCandidate.secret,
        );
        _usingMihomo = true;
      } else {
        _usingMihomo = false;
      }
      await _startByMode(
        settings.proxyMode,
        configFile,
        settings.apiPort,
        secret,
      );
      _activeApiPort = settings.apiPort;
      _activeApiSecret = secret;
      _connected = true;
      _connectedMode = settings.proxyMode;
      _killSwitchTripped = false;
      _configDirty = false;
      statusMessage = settings.proxyMode == ProxyMode.tun
          ? '已连接（TUN 模式）'
          : '已连接（系统代理）';
      _saveLastGood(
        compiled.json,
        settings,
        settings.apiPort,
        secret,
        mihomo: mihomoCandidate,
      );
      _addLog(
        '已连接，模式：${settings.proxyMode.wire}，路由：${settings.routingMode.name}',
      );
      for (final warning in compiled.warnings) {
        _addLog('提示：$warning');
      }
    } catch (e) {
      error = _humanizeError(e);
      _addLog('连接失败：$error');
      final rolledBack = await _rollbackToLastGood();
      if (!rolledBack) {
        _connected = false;
        _connectedMode = null;
        _configDirty = false;
        statusMessage = '连接失败';
      }
    } finally {
      _busy = false;
      _safeNotify();
      _drainPendingRoutingMode();
    }
  }

  bool _isIpLiteral(String value) {
    return InternetAddress.tryParse(value.trim()) != null;
  }

  Future<List<String>> _resolveHostIps(String host) async {
    final literal = InternetAddress.tryParse(host.trim());
    if (literal != null) return [literal.address];
    try {
      final addresses = await InternetAddress.lookup(host.trim());
      final ipv4 = addresses
          .where((a) => a.type == InternetAddressType.IPv4)
          .map((a) => a.address)
          .toList();
      final ipv6 = addresses
          .where((a) => a.type == InternetAddressType.IPv6)
          .map((a) => a.address)
          .toList();
      return [...ipv4, ...ipv6];
    } catch (_) {
      return const [];
    }
  }

  Future<int> _allocateFreePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  Future<void> _startMihomo(File configFile, int apiPort, String secret) async {
    if (!File(mihomoPath).existsSync()) {
      throw ConfigCompileException('找不到 mihomo 辅助核心：$mihomoPath');
    }
    if (mihomo.state != CoreRuntimeState.stopped) {
      await mihomo.stop();
    }
    final ok = await mihomo.start(
      configPath: configFile.path,
      apiPort: apiPort,
      apiSecret: secret,
    );
    if (!ok) {
      throw StateError(mihomo.lastError ?? 'mihomo 启动失败');
    }
  }

  Future<void> disconnect() async {
    if (_busy) return;
    _busy = true;
    statusMessage = '正在断开…';
    _safeNotify();
    try {
      await _disconnectActive(notify: false);
      error = null;
      statusMessage = '未连接';
      _addLog('已断开连接');
    } catch (e) {
      error = _humanizeError(e);
      statusMessage = '断开时发生错误';
      _addLog('断开失败：$error');
    } finally {
      _busy = false;
      _safeNotify();
      _drainPendingRoutingMode();
    }
  }

  void selectReleaseVersion(String version) {
    if (selectedReleaseVersion == version) return;
    selectedReleaseVersion = version;
    _safeNotify();
  }

  Future<void> checkForUpdates({bool silent = false}) async {
    if (_updateBusy || _shuttingDown || _disposed) return;
    _updateBusy = true;
    updateError = null;
    updateStatus = '正在从 GitHub 获取可用版本…';
    _updateProgress = null;
    if (!silent) _safeNotify();
    try {
      final releases = await updateService.fetchGitHubReleases(
        platform: AppPlatform.isAndroid
            ? UpdatePlatform.android
            : UpdatePlatform.windows,
      );
      availableReleases
        ..clear()
        ..addAll(releases);
      if (releases.isEmpty) {
        selectedReleaseVersion = null;
        final label = AppPlatform.isAndroid ? 'Android' : 'Windows';
        updateStatus = 'GitHub 仓库暂无可安装的 $label 发布版本';
      } else {
        if (selectedReleaseVersion == null ||
            !releases.any((r) => r.version == selectedReleaseVersion)) {
          selectedReleaseVersion = releases.first.version;
        }
        final latest = releases.first;
        if (latest.isNewerThan(appVersion)) {
          updateStatus = '发现新版本 v${latest.version}（共 ${releases.length} 个可选版本）';
          _addLog('发现新版本 v${latest.version}');
        } else {
          updateStatus = '已是最新版本 v$appVersion（共 ${releases.length} 个可选版本）';
        }
      }
    } catch (e) {
      final message = e is UpdateException ? e.message : e.toString();
      if (!silent) {
        updateError = message;
        updateStatus = '检查更新失败';
        _addLog('检查更新失败：$message');
      }
    } finally {
      _updateBusy = false;
      _safeNotify();
    }
  }

  Future<bool> downloadAndInstallUpdate({UpdateManifest? target}) async {
    final candidate = target ?? selectedRelease ?? availableUpdate;
    if (_updateBusy || candidate == null) return false;
    _updateBusy = true;
    updateError = null;
    _updateProgress = 0;
    updateStatus = '正在校验版本信息…';
    _safeNotify();
    try {
      final manifest = await updateService.resolveChecksum(candidate);
      updateStatus = '正在从 GitHub 下载 v${manifest.version}…';
      _safeNotify();
      final targetDir = Directory(p.join(dataDir.path, 'updates'));
      final file = await updateService.downloadInstaller(
        manifest,
        targetDir: targetDir,
        onProgress: (received, total) {
          _updateProgress = total != null && total > 0
              ? received / total
              : null;
          _notifyLogSoon();
        },
      );
      updateStatus = '下载完成，准备安装…';
      _addLog('更新安装包已下载并通过 SHA-256 校验（v${manifest.version}）');
      _safeNotify();
      if (AppPlatform.isAndroid) {
        await _disconnectActive(notify: false);
        await androidVpn.installApk(file.path);
        updateStatus = '已拉起系统安装程序';
        _updateBusy = false;
        _safeNotify();
        return true;
      }
      await shutdown();
      await Process.start(file.path, [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
        '/FORCECLOSEAPPLICATIONS',
      ], mode: ProcessStartMode.detached);
      updateStatus = '安装程序已启动，云梭即将退出';
      _addLog('更新安装程序已启动');
      _safeNotify();
      return true;
    } catch (e) {
      final message = e is UpdateException ? e.message : e.toString();
      updateError = message;
      updateStatus = '下载或启动更新失败';
      _updateBusy = false;
      _addLog('更新失败：$message');
      _safeNotify();
      return false;
    }
  }

  Future<void> _startByMode(
    ProxyMode mode,
    File configFile,
    int apiPort,
    String secret,
  ) async {
    if (mode == ProxyMode.systemProxy) {
      try {
        if (helper.hasSession) await helper.stop();
      } catch (_) {
        // Ignore a stale helper; the helper also has an idle timeout.
      }
      final ok = await core.start(
        configPath: configFile.path,
        apiPort: apiPort,
        apiSecret: secret,
      );
      if (!ok) throw StateError(core.lastError ?? 'sing-box 启动失败');
      try {
        final effectiveBypass = SystemProxyService.buildEffectiveBypass(
          baseBypass: settings.systemProxyBypass,
          routingMode: settings.routingMode,
          rules: routing.rules,
        );
        systemProxy.enable(
          port: settings.mixedPort,
          bypass: effectiveBypass,
        );
      } catch (e) {
        await core.stop();
        throw StateError('设置系统代理失败：$e');
      }
    } else {
      systemProxy.reconcileAtStartup();
      if (core.state != CoreRuntimeState.stopped) await core.stop();
      if (!File(helperPath).existsSync()) {
        throw ConfigCompileException('找不到 TUN 助手：$helperPath');
      }
      final status = await helper.startTunnel(
        configPath: configFile.path,
        killSwitch: settings.killSwitch,
      );
      helperStatus = status;
      if (!status.running) {
        throw StateError(status.error ?? 'TUN 核心未能启动');
      }
      _startHeartbeat();
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _heartbeatTick(),
    );
  }

  Future<void> _heartbeatTick() async {
    if (_heartbeatInFlight) return;
    _heartbeatInFlight = true;
    try {
      final status = await helper.status();
      helperStatus = status;
      if (_connected && _connectedMode == ProxyMode.tun && !status.running) {
        _handleCoreLost(status.error ?? 'TUN 核心已退出');
      }
    } catch (e) {
      if (_connected && _connectedMode == ProxyMode.tun) {
        _handleCoreLost('TUN 助手连接中断：$e');
      }
    } finally {
      _heartbeatInFlight = false;
    }
  }

  void _handleCoreLost(String message) {
    if (!_connected) return;
    final lostMode = _connectedMode;
    final protect =
        lostMode == ProxyMode.tun &&
        settings.proxyMode == ProxyMode.tun &&
        settings.killSwitch;
    _heartbeatTimer?.cancel();
    _connected = false;
    _connectedMode = null;
    _activeApiPort = null;
    _activeApiSecret = null;
    if (protect) {
      _killSwitchTripped = true;
      _error('TUN 连接已断开，Kill Switch 将阻断外网：$message');
      statusMessage = 'Kill Switch 阻断中';
      _addLog('TUN 连接已断开，已触发 Kill Switch：$message');
      unawaited(() async {
        try {
          await mihomo.stop();
        } catch (_) {
          // Ignore upstream cleanup errors.
        }
        _usingMihomo = false;
        try {
          helperStatus = await helper.engageKillSwitch();
          _addLog('Kill Switch 已通知助手阻断外网');
        } catch (e) {
          _addLog('无法通知助手启用 Kill Switch：$e');
        }
        _safeNotify();
      }());
      _safeNotify();
      return;
    }
    final prefix = lostMode == ProxyMode.tun ? 'TUN 连接已断开' : '核心异常退出';
    _error('$prefix：$message');
    statusMessage = lostMode == ProxyMode.tun ? '连接已断开' : '核心异常退出';
    _addLog('$prefix：$message');
    unawaited(() async {
      try {
        await mihomo.stop();
      } catch (_) {
        // Ignore upstream cleanup errors.
      }
      _usingMihomo = false;
      if (lostMode == ProxyMode.tun) {
        try {
          await helper.stop();
        } catch (_) {
          // The helper idle timeout cleans up.
        }
      } else {
        try {
          systemProxy.disable();
        } catch (_) {
          // Reconciliation at the next startup cleans up.
        }
      }
    }());
    _safeNotify();
  }

  Future<void> releaseKillSwitchBlock() async {
    if (_busy) return;
    _busy = true;
    statusMessage = '正在解除阻断…';
    _safeNotify();
    try {
      final existing = await helper.statusIfRunning();
      if (existing == null &&
          File(
            p.join(store.runtimeDir.path, 'killswitch_state.json'),
          ).existsSync()) {
        await helper.ensureStarted();
        await helper.stop();
      } else {
        await helper.stopIfRunning();
      }
      helperStatus = null;
      _killSwitchTripped = false;
      _connected = false;
      _connectedMode = null;
      error = null;
      statusMessage = '未连接';
      _addLog('已解除 Kill Switch 阻断');
    } catch (e) {
      error = '解除 Kill Switch 阻断失败：${_humanizeError(e)}';
      _addLog(error!);
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  void _error(String message) {
    error = message;
  }

  Future<void> _connectAndroid() async {
    if (settings.routingMode == RoutingMode.rule) {
      await _ensureRequiredRuleSetsDownloaded();
    }
    if (_connected) {
      await _disconnectActive(notify: false);
    } else {
      await _safeStopResidual();
    }
    final active = activeProfile;
    final secret = newSecret(24);
    final compiled = const ConfigCompiler().compile(
      settings: settings,
      profiles: profiles,
      routing: routing,
      dns: dns,
      apiSecret: secret,
      ruleSets: ruleSets,
      ruleSetsDirectory: p.join(dataDir.path, 'rule-sets'),
      androidVpn: true,
    );
    final runtime = store.runtimeDir;
    runtime.createSync(recursive: true);
    final configFile = File(p.join(runtime.path, 'sing-box.json'));
    _atomicWrite(configFile, compiled.json);

    final checkError = await androidVpn.checkConfig(compiled.json);
    if (checkError != null && checkError.trim().isNotEmpty) {
      throw ConfigCompileException('sing-box 配置校验失败：$checkError');
    }
    final prepared = await androidVpn.prepareVpn();
    if (!prepared) {
      throw const ConfigCompileException('未授予 VPN 权限，无法启动代理');
    }
    await androidVpn.startVpn(
      configJson: compiled.json,
      profileName: active?.displayName ?? '直连模式',
    );
    _activeApiPort = settings.apiPort;
    _activeApiSecret = secret;
    _connected = true;
    _connectedMode = ProxyMode.tun;
    _killSwitchTripped = false;
    _configDirty = false;
    statusMessage = '已连接（Android VPN）';
    _saveLastGood(compiled.json, settings, settings.apiPort, secret);
    _addLog('Android VPN 已连接，路由：${settings.routingMode.name}');
    for (final warning in compiled.warnings) {
      _addLog('提示：$warning');
    }
  }

  Future<void> _disconnectActive({bool notify = true}) async {
    _heartbeatTimer?.cancel();
    if (AppPlatform.isAndroid) {
      try {
        await androidVpn.stopVpn();
      } catch (e) {
        _addLog('停止 Android VPN 失败：$e');
      }
      _usingMihomo = false;
      _activeApiPort = null;
      _activeApiSecret = null;
      _connected = false;
      _connectedMode = null;
      _killSwitchTripped = false;
      if (notify) _safeNotify();
      return;
    }
    final mode = _connectedMode;
    if (mode == ProxyMode.tun || helper.hasSession) {
      try {
        await helper.stop();
      } catch (e) {
        _addLog('停止 TUN 助手失败：$e');
      }
    }
    if (mode == ProxyMode.systemProxy || systemProxy.readBackup() != null) {
      try {
        systemProxy.disable();
      } finally {
        await core.stop();
      }
    } else if (core.state != CoreRuntimeState.stopped) {
      await core.stop();
    }
    if (mihomo.state != CoreRuntimeState.stopped) {
      try {
        await mihomo.stop();
      } catch (e) {
        _addLog('停止 mihomo 上游失败：$e');
      }
    }
    _usingMihomo = false;
    _activeApiPort = null;
    _activeApiSecret = null;
    _connected = false;
    _connectedMode = null;
    _killSwitchTripped = false;
    if (notify) _safeNotify();
  }

  Future<void> _safeStopResidual() async {
    _heartbeatTimer?.cancel();
    if (AppPlatform.isAndroid) {
      try {
        await androidVpn.stopVpn();
      } catch (_) {}
      _usingMihomo = false;
      _activeApiPort = null;
      _activeApiSecret = null;
      _killSwitchTripped = false;
      return;
    }
    try {
      await helper.stopIfRunning();
    } catch (_) {
      // The helper idle timeout will clean up.
    }
    try {
      if (systemProxy.readBackup() != null) systemProxy.disable();
    } catch (_) {
      // Reconciliation at next startup handles leftovers.
    }
    if (core.state != CoreRuntimeState.stopped) {
      try {
        await core.stop();
      } catch (_) {
        // Ignore residual stop errors.
      }
    }
    if (mihomo.state != CoreRuntimeState.stopped) {
      try {
        await mihomo.stop();
      } catch (_) {
        // Ignore residual upstream stop errors.
      }
    }
    _usingMihomo = false;
    _activeApiPort = null;
    _activeApiSecret = null;
    _killSwitchTripped = false;
  }

  void _atomicWrite(File target, String text) {
    final temp = File('${target.path}.tmp');
    temp.writeAsStringSync(text, flush: true);
    if (target.existsSync()) target.deleteSync();
    temp.renameSync(target.path);
  }

  void _saveLastGood(
    String configJson,
    AppSettings committedSettings,
    int apiPort,
    String secret, {
    _MihomoCandidate? mihomo,
  }) {
    try {
      final runtime = store.runtimeDir;
      _atomicWrite(File(p.join(runtime.path, 'last-good.json')), configJson);
      final mihomoConfigFile = File(
        p.join(runtime.path, 'last-good-mihomo.json'),
      );
      if (mihomo != null) {
        _atomicWrite(mihomoConfigFile, mihomo.configJson);
      } else if (mihomoConfigFile.existsSync()) {
        mihomoConfigFile.deleteSync();
      }
      _atomicWrite(
        File(p.join(runtime.path, 'last-good-meta.json')),
        const JsonEncoder.withIndent('  ').convert({
          'settings': committedSettings.toJson(),
          'apiPort': apiPort,
          'apiSecret': secret,
          if (mihomo != null)
            'mihomo': {
              'apiPort': mihomo.apiPort,
              'apiSecret': mihomo.secret,
              'mixedPort': mihomo.mixedPort,
            },
          'savedAt': DateTime.now().toUtc().toIso8601String(),
        }),
      );
    } catch (e) {
      _addLog('保存 last-good 配置失败：$e');
    }
  }

  Future<bool> _rollbackToLastGood() async {
    if (AppPlatform.isAndroid) {
      await _safeStopResidual();
      return false;
    }
    final runtime = store.runtimeDir;
    final config = File(p.join(runtime.path, 'last-good.json'));
    final metaFile = File(p.join(runtime.path, 'last-good-meta.json'));
    if (!config.existsSync() || !metaFile.existsSync()) {
      await _safeStopResidual();
      return false;
    }
    final attemptedSettings = settings;
    try {
      final meta = jsonDecode(metaFile.readAsStringSync());
      if (meta is! Map) throw const FormatException('last-good 元数据无效');
      final snapshot = meta['settings'];
      if (snapshot is! Map) throw const FormatException('last-good 设置无效');
      final previousSettings = AppSettings.fromJson(
        snapshot.cast<String, dynamic>(),
      );
      final apiPort = (meta['apiPort'] as num?)?.toInt();
      final secret = meta['apiSecret'] as String?;
      if (apiPort == null || secret == null) {
        throw const FormatException('last-good 缺少 API 信息');
      }
      final mihomoMeta = meta['mihomo'];
      _MihomoCandidate? mihomoCandidate;
      if (mihomoMeta is Map) {
        final mihomoConfigFile = File(
          p.join(runtime.path, 'last-good-mihomo.json'),
        );
        if (!mihomoConfigFile.existsSync()) {
          throw const FormatException('last-good 缺少 mihomo 配置');
        }
        final mihomoApiPort = (mihomoMeta['apiPort'] as num?)?.toInt();
        final mihomoSecret = mihomoMeta['apiSecret'] as String?;
        final mihomoMixedPort = (mihomoMeta['mixedPort'] as num?)?.toInt();
        if (mihomoApiPort == null ||
            mihomoSecret == null ||
            mihomoMixedPort == null) {
          throw const FormatException('last-good 的 mihomo 元数据无效');
        }
        final content = mihomoConfigFile.readAsStringSync();
        final mihomoActive = File(p.join(runtime.path, 'mihomo.json'));
        _atomicWrite(mihomoActive, content);
        mihomoCandidate = _MihomoCandidate(
          configJson: content,
          mixedPort: mihomoMixedPort,
          apiPort: mihomoApiPort,
          secret: mihomoSecret,
        );
      }
      await _safeStopResidual();
      settings = previousSettings;
      store.saveSettings(settings);
      final activeFile = File(p.join(runtime.path, 'sing-box.json'));
      _atomicWrite(activeFile, config.readAsStringSync());
      if (mihomoCandidate != null) {
        await _startMihomo(
          File(p.join(runtime.path, 'mihomo.json')),
          mihomoCandidate.apiPort,
          mihomoCandidate.secret,
        );
        _usingMihomo = true;
      } else {
        _usingMihomo = false;
      }
      await _startByMode(
        previousSettings.proxyMode,
        activeFile,
        apiPort,
        secret,
      );
      _activeApiPort = apiPort;
      _activeApiSecret = secret;
      _connected = true;
      _connectedMode = previousSettings.proxyMode;
      _configDirty = false;
      statusMessage = '新配置失败，已恢复上一份可用配置';
      _addLog('已回退到上一份可用配置（${previousSettings.proxyMode.wire}）');
      return true;
    } catch (e) {
      _addLog('回退失败：${_humanizeError(e)}');
      settings = attemptedSettings;
      store.saveSettings(settings);
      await _safeStopResidual();
      return false;
    }
  }

  String _humanizeError(Object e) {
    if (e is ConfigCompileException) return e.message;
    if (e is SubscriptionException) return e.message;
    if (e is UacCancelledException) return e.toString();
    if (e is HelperApiException) return e.message;
    return e.toString();
  }

  Future<void> shutdown() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    _androidEventsSub?.cancel();
    _heartbeatTimer?.cancel();
    _autoUpdateTimer?.cancel();
    _initialSubTimer?.cancel();
    _initialRuleSetTimer?.cancel();
    _initialUpdateTimer?.cancel();
    _updateTimer?.cancel();
    _logNotifyTimer?.cancel();
    try {
      await _disconnectActive(notify: false);
    } catch (_) {
      // Best effort during app exit.
    }
    try {
      await helper.stopIfRunning();
    } catch (_) {
      // The helper has an idle timeout.
    }
    try {
      await core.dispose();
    } catch (_) {
      // Ignore.
    }
    try {
      await mihomo.dispose();
    } catch (_) {
      // Ignore.
    }
    helper.close();
    subscriptionService.close();
    ruleSetService.close();
    updateService.close();
    _launchAtLogin?.dispose();
    _launchAtLogin = null;
  }
}

class _MihomoCandidate {
  final String configJson;
  final int mixedPort;
  final int apiPort;
  final String secret;

  const _MihomoCandidate({
    required this.configJson,
    required this.mixedPort,
    required this.apiPort,
    required this.secret,
  });
}
