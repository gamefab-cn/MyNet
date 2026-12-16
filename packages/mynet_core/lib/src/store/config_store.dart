import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/app_settings.dart';
import '../models/dns_config.dart';
import '../models/proxy_profile.dart';
import '../models/routing.dart';
import '../models/rule_set.dart';
import '../models/rule_set_presets.dart';
import '../models/subscription.dart';

/// Plain-text portable configuration store.
///
/// The files under [root] are the single source of truth. Sensitive values are
/// intentionally stored in clear text so the data directory can be inspected,
/// hand-edited and backed up.
class ConfigStore {
  static const int currentSchemaVersion = 1;

  final Directory root;
  final List<String> warnings = [];

  ConfigStore(this.root);

  Directory get runtimeDir => Directory(p.join(root.path, 'runtime'));
  Directory get logsDir => Directory(p.join(root.path, 'logs'));
  Directory get ruleSetsDir => Directory(p.join(root.path, 'rule-sets'));
  Directory get backupsDir => Directory(p.join(root.path, 'backups'));

  File file(String name) => File(p.join(root.path, name));
  File get settingsFile => file('settings.json');
  File get profilesFile => file('profiles.json');
  File get subscriptionsFile => file('subscriptions.json');
  File get routingFile => file('routing.json');
  File get dnsFile => file('dns.json');
  File get ruleSetsFile => file('rule-sets.json');

  void ensureLayout() {
    root.createSync(recursive: true);
    for (final dir in [runtimeDir, logsDir, ruleSetsDir, backupsDir]) {
      dir.createSync(recursive: true);
    }
  }

  /// Writes default files for a fresh data directory.
  void ensureDefaults() {
    ensureLayout();
    if (!settingsFile.existsSync()) saveSettings(AppSettings());
    if (!profilesFile.existsSync()) saveProfiles([]);
    if (!subscriptionsFile.existsSync()) saveSubscriptions([]);
    if (!routingFile.existsSync()) saveRouting(createDefaultRoutingConfig());
    if (!dnsFile.existsSync()) saveDns(DnsConfig());
    if (!ruleSetsFile.existsSync()) saveRuleSets(createDefaultRuleSets());
  }

  AppSettings loadSettings() {
    final json = _readObject('settings.json');
    return json == null ? AppSettings() : AppSettings.fromJson(json);
  }

  List<ProxyProfile> loadProfiles() {
    final json = _readObject('profiles.json');
    final items = json?['items'];
    if (items is! List) return [];
    final result = <ProxyProfile>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      try {
        result.add(ProxyProfile.fromJson(item.cast<String, dynamic>()));
      } catch (e) {
        warnings.add('profiles.json 第 ${i + 1} 个节点无效，已跳过：$e');
      }
    }
    return result;
  }

  List<Subscription> loadSubscriptions() {
    final json = _readObject('subscriptions.json');
    final items = json?['items'];
    if (items is! List) return [];
    final result = <Subscription>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      try {
        result.add(Subscription.fromJson(item.cast<String, dynamic>()));
      } catch (e) {
        warnings.add('subscriptions.json 第 ${i + 1} 项无效，已跳过：$e');
      }
    }
    return result;
  }

  RoutingConfig loadRouting() {
    final json = _readObject('routing.json');
    return json == null ? RoutingConfig() : RoutingConfig.fromJson(json);
  }

  DnsConfig loadDns() {
    final json = _readObject('dns.json');
    return json == null ? DnsConfig() : DnsConfig.fromJson(json);
  }

  List<RuleSetEntry> loadRuleSets() {
    final json = _readObject('rule-sets.json');
    final items = json?['items'];
    if (items is! List) return [];
    final result = <RuleSetEntry>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      try {
        result.add(RuleSetEntry.fromJson(item.cast<String, dynamic>()));
      } catch (e) {
        warnings.add('rule-sets.json 第 ${i + 1} 项无效，已跳过：$e');
      }
    }
    return result;
  }

  void saveSettings(AppSettings settings) {
    _writeObject('settings.json', settings.toJson());
  }

  void saveProfiles(List<ProxyProfile> profiles) {
    _writeObject('profiles.json', {
      'schemaVersion': currentSchemaVersion,
      'items': profiles.map((e) => e.toJson()).toList(),
    });
  }

  void saveSubscriptions(List<Subscription> subscriptions) {
    _writeObject('subscriptions.json', {
      'schemaVersion': currentSchemaVersion,
      'items': subscriptions.map((e) => e.toJson()).toList(),
    });
  }

  void saveRouting(RoutingConfig routing) {
    _writeObject('routing.json', routing.toJson());
  }

  void saveDns(DnsConfig dns) {
    _writeObject('dns.json', dns.toJson());
  }

  void saveRuleSets(List<RuleSetEntry> ruleSets) {
    _writeObject('rule-sets.json', {
      'schemaVersion': currentSchemaVersion,
      'items': ruleSets.map((e) => e.toJson()).toList(),
    });
  }

  Map<String, dynamic>? _readObject(String name) {
    final target = file(name);
    if (!target.existsSync()) return null;

    final primary = _tryReadObject(target);
    if (primary != null) return primary;

    warnings.add('$name 无法解析，正在尝试从备份恢复');
    final backup = File('${target.path}.bak');
    final fallback = backup.existsSync() ? _tryReadObject(backup) : null;
    if (fallback != null) {
      try {
        target.writeAsStringSync(backup.readAsStringSync(), flush: true);
        warnings.add('$name 已从备份恢复');
      } catch (e) {
        warnings.add('$name 备份恢复写回失败：$e');
      }
      return fallback;
    }

    final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    try {
      target.renameSync('${target.path}.corrupt-$stamp');
      warnings.add('$name 已损坏，已重命名为 .corrupt-$stamp 并使用默认值');
    } catch (e) {
      warnings.add('$name 已损坏且无法移走：$e');
    }
    return null;
  }

  Map<String, dynamic>? _tryReadObject(File file) {
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) return decoded.cast<String, dynamic>();
      return null;
    } catch (_) {
      return null;
    }
  }

  void _writeObject(String name, Map<String, dynamic> json) {
    ensureLayout();
    final target = file(name);
    final tmp = File('${target.path}.tmp');
    final backup = File('${target.path}.bak');
    final text = '${const JsonEncoder.withIndent('  ').convert(json)}\n';
    tmp.writeAsStringSync(text, flush: true);
    if (target.existsSync()) {
      target.copySync(backup.path);
      target.deleteSync();
    }
    tmp.renameSync(target.path);
  }

  /// Creates a portable backup containing all source files.
  FileSystemEntity exportBackup() {
    ensureLayout();
    final dir = Directory(
      p.join(
        backupsDir.path,
        'mynet-backup-${DateTime.now().toUtc().toIso8601String().replaceAll(':', '-')}',
      ),
    );
    dir.createSync(recursive: true);
    for (final name in [
      'settings.json',
      'profiles.json',
      'subscriptions.json',
      'routing.json',
      'dns.json',
    ]) {
      final source = file(name);
      if (source.existsSync()) source.copySync(p.join(dir.path, name));
    }
    if (Platform.isWindows) {
      final zip = File('${dir.path}.zip');
      Process.runSync('powershell', [
        '-NoProfile',
        '-Command',
        "Compress-Archive -Path '${dir.path}\\*' -DestinationPath '${zip.path}' -Force",
      ]);
      if (zip.existsSync()) {
        dir.deleteSync(recursive: true);
        return zip;
      }
    }
    return dir;
  }
}
