import 'dart:convert';
import 'dart:io';

import 'windows/system_proxy_registry.dart';

class SystemProxyBackup {
  final SystemProxyState original;
  final String appliedProxyServer;
  final String createdAt;

  const SystemProxyBackup({
    required this.original,
    required this.appliedProxyServer,
    required this.createdAt,
  });

  factory SystemProxyBackup.fromJson(Map<String, dynamic> json) {
    return SystemProxyBackup(
      original: SystemProxyState.fromJson(
        (json['original'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      appliedProxyServer: json['appliedProxyServer'] as String? ?? '',
      createdAt: json['createdAt'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'original': original.toJson(),
    'appliedProxyServer': appliedProxyServer,
    'createdAt': createdAt,
  };
}

/// Manages the per-user WinINet proxy and restores the previous state when the
/// application exits or recovers from a crash.
class SystemProxyService {
  final File backupFile;
  final SystemProxyRegistry registry;

  SystemProxyService({required this.backupFile, SystemProxyRegistry? registry})
    : registry = registry ?? WindowsSystemProxyRegistry();

  SystemProxyBackup? readBackup() {
    try {
      if (!backupFile.existsSync()) return null;
      final decoded = jsonDecode(backupFile.readAsStringSync());
      if (decoded is! Map) return null;
      return SystemProxyBackup.fromJson(decoded.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  void _writeBackup(SystemProxyBackup backup) {
    backupFile.parent.createSync(recursive: true);
    backupFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(backup.toJson()),
      flush: true,
    );
  }

  /// Enables the system proxy pointing to the local mixed inbound.
  ///
  /// The first call captures the user's original settings. Repeated calls while
  /// already enabled keep that original snapshot and only update the port.
  void enable({required int port, required String bypass}) {
    final current = registry.read();
    final server = '127.0.0.1:$port';
    final existing = readBackup();
    final backup = existing != null
        ? SystemProxyBackup(
            original: existing.original,
            appliedProxyServer: server,
            createdAt: existing.createdAt,
          )
        : SystemProxyBackup(
            original: current,
            appliedProxyServer: server,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          );
    _writeBackup(backup);
    registry.setDword('ProxyEnable', 1);
    registry.setString('ProxyServer', server);
    registry.setString('ProxyOverride', bypass);
    registry.notify();
  }

  /// Restores original settings if the current settings still belong to us.
  ///
  /// Returns true when a restore was performed.
  bool disable() {
    final backup = readBackup();
    if (backup == null) return false;
    final current = registry.read();
    final stillOurs =
        current.enabled && current.proxyServer == backup.appliedProxyServer;
    if (stillOurs) {
      _restore(backup.original);
    }
    try {
      backupFile.deleteSync();
    } catch (_) {
      // The next startup reconciliation will clean up.
    }
    return stillOurs;
  }

  /// Called once when the application starts. Returns true if a leftover proxy
  /// from a previous MyNet process was restored.
  bool reconcileAtStartup() {
    final backup = readBackup();
    if (backup == null) return false;
    final current = registry.read();
    final stillOurs =
        current.enabled && current.proxyServer == backup.appliedProxyServer;
    if (stillOurs) {
      _restore(backup.original);
    }
    try {
      backupFile.deleteSync();
    } catch (_) {
      // Ignore; reconciliation is best-effort.
    }
    return stillOurs;
  }

  void _restore(SystemProxyState original) {
    final enable = original.proxyEnable;
    if (enable == null) {
      registry.deleteValue('ProxyEnable');
    } else {
      registry.setDword('ProxyEnable', enable);
    }
    final server = original.proxyServer;
    if (server == null) {
      registry.deleteValue('ProxyServer');
    } else {
      registry.setString('ProxyServer', server);
    }
    final override = original.proxyOverride;
    if (override == null) {
      registry.deleteValue('ProxyOverride');
    } else {
      registry.setString('ProxyOverride', override);
    }
    registry.notify();
  }
}
