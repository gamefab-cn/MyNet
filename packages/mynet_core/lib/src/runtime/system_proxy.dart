import 'dart:convert';
import 'dart:io';

import '../models/app_settings.dart';
import '../models/routing.dart';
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
  static const List<String> _builtinLocalBypassSuffixes = [
    'local',
    'lan',
    'internal',
    'home.arpa',
  ];

  static const int _maxBypassLength = 1600;

  /// Builds the effective Windows `ProxyOverride` string for [routingMode].
  ///
  /// In rule mode this appends common LAN suffixes (`*.local`, `*.lan`,
  /// `*.internal`, `*.home.arpa`) and unshadowed user `direct` domain / suffix
  /// rules so browsers resolve intranet hosts directly via Windows DNS & hosts
  /// instead of routing them through the local proxy.
  static String buildEffectiveBypass({
    required String baseBypass,
    required RoutingMode routingMode,
    required List<RoutingRule> rules,
  }) {
    final entries = <String>[];
    final seen = <String>{};
    var currentLength = 0;

    void addEntry(String raw) {
      final item = raw.trim();
      if (item.isEmpty) return;
      final key = item.toLowerCase();
      if (seen.contains(key)) return;
      final nextLength = entries.isEmpty
          ? item.length
          : currentLength + 1 + item.length;
      if (entries.isNotEmpty && nextLength > _maxBypassLength) return;
      seen.add(key);
      entries.add(item);
      currentLength = nextLength;
    }

    for (final part in baseBypass.split(RegExp(r'[;,\s]+'))) {
      addEntry(part);
    }
    if (routingMode != RoutingMode.rule) {
      return entries.join(';');
    }

    final blockedBuiltinSuffixes = <String>{};
    for (final rule in rules) {
      if (!rule.enabled || rule.action == RouteAction.direct) continue;
      if (rule.kind != RuleKind.domain &&
          rule.kind != RuleKind.domainSuffix &&
          rule.kind != RuleKind.domainKeyword) {
        continue;
      }
      final lower = rule.value.toLowerCase();
      for (final suffix in _builtinLocalBypassSuffixes) {
        if (lower.contains(suffix)) blockedBuiltinSuffixes.add(suffix);
      }
    }
    for (final suffix in _builtinLocalBypassSuffixes) {
      if (!blockedBuiltinSuffixes.contains(suffix)) {
        addEntry('*.$suffix');
      }
    }

    var hasHigherNonDirectRule = false;
    for (final rule in rules) {
      if (!rule.enabled) continue;
      if (rule.action != RouteAction.direct) {
        if (rule.kind == RuleKind.domain ||
            rule.kind == RuleKind.domainSuffix ||
            rule.kind == RuleKind.domainKeyword ||
            rule.kind == RuleKind.ruleSet) {
          hasHigherNonDirectRule = true;
        }
        continue;
      }
      if (hasHigherNonDirectRule) continue;
      if (rule.kind == RuleKind.domain) {
        for (final host in _normalizeBypassDomains(rule.value)) {
          addEntry(host);
        }
      } else if (rule.kind == RuleKind.domainSuffix) {
        for (final suffix in _normalizeBypassDomains(rule.value)) {
          addEntry('*.$suffix');
          addEntry(suffix);
        }
      }
    }
    return entries.join(';');
  }

  static List<String> _normalizeBypassDomains(String value) {
    final result = <String>[];
    for (final raw in value.split(RegExp(r'[,，;；\s]+'))) {
      var item = raw.trim();
      if (item.isEmpty) continue;
      if (item.contains('://')) {
        final uri = Uri.tryParse(item);
        if (uri != null && uri.host.isNotEmpty) {
          item = uri.host;
        } else {
          item = item.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '');
        }
      }
      final slashIndex = item.indexOf('/');
      if (slashIndex >= 0) item = item.substring(0, slashIndex);
      final queryIndex = item.indexOf('?');
      if (queryIndex >= 0) item = item.substring(0, queryIndex);
      final hashIndex = item.indexOf('#');
      if (hashIndex >= 0) item = item.substring(0, hashIndex);
      final colonIndex = item.lastIndexOf(':');
      if (colonIndex > 0 && !item.contains(']')) {
        final maybePort = int.tryParse(item.substring(colonIndex + 1));
        if (maybePort != null) {
          item = item.substring(0, colonIndex);
        }
      }
      while (item.startsWith('*.') || item.startsWith('.')) {
        item = item.startsWith('*.') ? item.substring(2) : item.substring(1);
      }
      while (item.endsWith('.')) {
        item = item.substring(0, item.length - 1);
      }
      item = item.trim().toLowerCase();
      if (item.isNotEmpty) result.add(item);
    }
    return result;
  }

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
