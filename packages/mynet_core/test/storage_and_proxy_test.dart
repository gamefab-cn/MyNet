import 'dart:io';

import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

class FakeRegistry implements SystemProxyRegistry {
  SystemProxyState state;
  int notifyCount = 0;

  FakeRegistry(this.state);

  @override
  SystemProxyState read() => state;

  @override
  void setDword(String name, int value) {
    state = SystemProxyState(
      proxyEnable: name == 'ProxyEnable' ? value : state.proxyEnable,
      proxyServer: state.proxyServer,
      proxyOverride: state.proxyOverride,
    );
  }

  @override
  void setString(String name, String value) {
    state = SystemProxyState(
      proxyEnable: state.proxyEnable,
      proxyServer: name == 'ProxyServer' ? value : state.proxyServer,
      proxyOverride: name == 'ProxyOverride' ? value : state.proxyOverride,
    );
  }

  @override
  void deleteValue(String name) {
    state = SystemProxyState(
      proxyEnable: name == 'ProxyEnable' ? null : state.proxyEnable,
      proxyServer: name == 'ProxyServer' ? null : state.proxyServer,
      proxyOverride: name == 'ProxyOverride' ? null : state.proxyOverride,
    );
  }

  @override
  void notify() => notifyCount++;
}

void main() {
  group('ConfigStore', () {
    late Directory temp;
    late ConfigStore store;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('mynet_store_test_');
      store = ConfigStore(temp);
      store.ensureDefaults();
    });

    tearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('creates and re-reads plaintext defaults', () {
      expect(File(p.join(temp.path, 'settings.json')).existsSync(), isTrue);
      expect(File(p.join(temp.path, 'profiles.json')).existsSync(), isTrue);
      expect(store.loadSettings().mixedPort, 2080);
      expect(store.loadProfiles(), isEmpty);
      final text = File(p.join(temp.path, 'settings.json')).readAsStringSync();
      expect(text, contains('"routingMode": "rule"'));
      expect(text, contains('"schemaVersion": 1'));

      final ruleSets = store.loadRuleSets();
      expect(ruleSets, hasLength(2));
      expect(ruleSets[0].id, defaultRuleSetCnId);
      expect(ruleSets[0].name, 'geosite-cn');
      expect(ruleSets[0].format, 'binary');
      expect(
        ruleSets[0].url,
        'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@sing/geo/geosite/cn.srs',
      );
      expect(ruleSets[1].id, defaultRuleSetNonCnId);
      expect(ruleSets[1].name, 'geosite-geolocation-!cn');
      expect(ruleSets[1].format, 'binary');
      expect(
        ruleSets[1].url,
        'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@sing/geo/geosite/geolocation-!cn.srs',
      );

      final routing = store.loadRouting();
      expect(routing.rules, hasLength(2));
      expect(routing.rules[0].kind, RuleKind.ruleSet);
      expect(routing.rules[0].value, defaultRuleSetNonCnId);
      expect(routing.rules[0].action, RouteAction.proxy);
      expect(routing.rules[0].enabled, isTrue);
      expect(routing.rules[1].kind, RuleKind.ruleSet);
      expect(routing.rules[1].value, defaultRuleSetCnId);
      expect(routing.rules[1].action, RouteAction.direct);
      expect(routing.rules[1].enabled, isTrue);
    });

    test('remembers modified settings and profile fields', () {
      final settings = store.loadSettings()
        ..activeProfileId = 'node-1'
        ..routingMode = RoutingMode.global
        ..proxyMode = ProxyMode.tun;
      store.saveSettings(settings);
      final profile = ProxyProfile(
        id: 'node-1',
        name: '节点',
        protocol: ProxyProtocol.vless,
        server: 'example.com',
        port: 443,
        uuid: 'uuid',
        subscriptionId: 'sub-1',
      )..refreshSourceKey();
      store.saveProfiles([profile]);
      final loaded = store.loadProfiles().single;
      expect(loaded.name, '节点');
      expect(loaded.subscriptionId, 'sub-1');
      expect(store.loadSettings().proxyMode, ProxyMode.tun);
    });

    test('recovers a corrupt primary file from the backup', () {
      final settings = store.loadSettings()..activeProfileId = 'node-x';
      store.saveSettings(settings);
      // The previous defaults are now in settings.json.bak.
      store.settingsFile.writeAsStringSync('{not valid json');
      final loaded = store.loadSettings();
      expect(loaded.activeProfileId, isNull);
      expect(store.warnings.join(), contains('从备份恢复'));
      expect(store.settingsFile.readAsStringSync(), contains('routingMode'));
    });

    test('quarantines an unrecoverable corrupt file', () {
      File(p.join(temp.path, 'dns.json')).writeAsStringSync('garbage');
      final dns = store.loadDns();
      expect(dns.remoteServer, '1.1.1.1');
      expect(
        temp
            .listSync()
            .where((e) => e.path.contains('dns.json.corrupt-'))
            .length,
        1,
      );
    });

    test('subscription files round-trip', () {
      final sub = Subscription(
        name: '机场',
        url: 'https://example.com/sub?token=abc',
        nodeCount: 2,
      );
      store.saveSubscriptions([sub]);
      final loaded = store.loadSubscriptions().single;
      expect(loaded.url, contains('token=abc'));
      expect(loaded.autoUpdate, isTrue);
      expect(loaded.id, sub.id);
    });
  });

  group('SystemProxyService', () {
    late Directory temp;
    const original = SystemProxyState(
      proxyEnable: 1,
      proxyServer: 'corp-proxy:8080',
      proxyOverride: 'corp.local',
    );

    setUp(() {
      temp = Directory.systemTemp.createTempSync('mynet_proxy_test_');
    });

    tearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('sets the system proxy and restores original state', () {
      final registry = FakeRegistry(original);
      final service = SystemProxyService(
        backupFile: File(p.join(temp.path, 'system_proxy_backup.json')),
        registry: registry,
      );
      service.enable(port: 2080, bypass: '<local>');
      expect(registry.state.enabled, isTrue);
      expect(registry.state.proxyServer, '127.0.0.1:2080');
      expect(registry.state.proxyOverride, '<local>');
      expect(service.readBackup()!.original.proxyServer, 'corp-proxy:8080');

      expect(service.disable(), isTrue);
      expect(registry.state.enabled, isTrue);
      expect(registry.state.proxyServer, 'corp-proxy:8080');
      expect(registry.state.proxyOverride, 'corp.local');
      expect(service.readBackup(), isNull);
      expect(registry.notifyCount, 2);
    });

    test('reconciles a proxy left behind by a crashed process', () {
      final registry = FakeRegistry(original);
      final file = File(p.join(temp.path, 'system_proxy_backup.json'));
      SystemProxyService(
        backupFile: file,
        registry: registry,
      ).enable(port: 2080, bypass: '<local>');
      final recovered = SystemProxyService(
        backupFile: file,
        registry: registry,
      );
      expect(recovered.reconcileAtStartup(), isTrue);
      expect(registry.state.proxyServer, 'corp-proxy:8080');
      expect(file.existsSync(), isFalse);
    });

    test('does not clobber proxy settings changed by the user', () {
      final registry = FakeRegistry(original);
      final service = SystemProxyService(
        backupFile: File(p.join(temp.path, 'system_proxy_backup.json')),
        registry: registry,
      );
      service.enable(port: 2080, bypass: '<local>');
      registry.setString('ProxyServer', 'user-proxy:9999');
      expect(service.disable(), isFalse);
      expect(registry.state.proxyServer, 'user-proxy:9999');
      expect(service.readBackup(), isNull);
    });

    test('remembers the original proxy across port changes', () {
      final registry = FakeRegistry(original);
      final service = SystemProxyService(
        backupFile: File(p.join(temp.path, 'system_proxy_backup.json')),
        registry: registry,
      );
      service.enable(port: 2080, bypass: 'a');
      service.enable(port: 2081, bypass: 'b');
      expect(registry.state.proxyServer, '127.0.0.1:2081');
      expect(service.readBackup()!.original.proxyServer, 'corp-proxy:8080');
      expect(service.readBackup()!.appliedProxyServer, '127.0.0.1:2081');
    });

    test('buildEffectiveBypass merges LAN wildcards and unshadowed direct rules in rule mode', () {
      final rules = [
        RoutingRule(
          kind: RuleKind.domainSuffix,
          value: 'local',
          action: RouteAction.direct,
        ),
        RoutingRule(
          kind: RuleKind.domain,
          value: 'gitea.company.com',
          action: RouteAction.direct,
        ),
        RoutingRule(
          kind: RuleKind.domainSuffix,
          value: 'unity.com',
          action: RouteAction.proxy,
        ),
        RoutingRule(
          kind: RuleKind.domainSuffix,
          value: 'after-proxy.com',
          action: RouteAction.direct,
        ),
      ];
      final ruleBypass = SystemProxyService.buildEffectiveBypass(
        baseBypass: '<local>;localhost;127.0.0.1',
        routingMode: RoutingMode.rule,
        rules: rules,
      );
      expect(ruleBypass.split(';'), containsAll([
        '<local>',
        'localhost',
        '127.0.0.1',
        '*.local',
        'local',
        '*.lan',
        '*.internal',
        '*.home.arpa',
        'gitea.company.com',
      ]));
      expect(ruleBypass, isNot(contains('after-proxy.com')));

      final globalBypass = SystemProxyService.buildEffectiveBypass(
        baseBypass: '<local>;localhost',
        routingMode: RoutingMode.global,
        rules: rules,
      );
      expect(globalBypass, '<local>;localhost');
    });
  });

  group('LogRedactor', () {
    test('redacts JSON secrets, bearer tokens and URL credentials', () {
      const input =
          '{"uuid":"abc","password":"p","short_id":"x"} Bearer tok123 '
          'vless://uuid@example.com:443?token=secret&x=1';
      final output = LogRedactor.redact(input);
      expect(output, isNot(contains('abc')));
      expect(output, isNot(contains('tok123')));
      expect(output, isNot(contains('uuid@example.com')));
      expect(output, isNot(contains('token=secret')));
    });

    test('redacts subscription URLs for logs', () {
      expect(
        LogRedactor.redactUrl('https://user:pass@example.com/sub?token=abc'),
        'https://example.com/sub?***',
      );
    });
  });

  group('UacLauncher.quoteWindowsArgument', () {
    test('quotes spaces and quotes with backslash rules', () {
      expect(UacLauncher.quoteWindowsArgument('--data-dir'), '--data-dir');
      expect(
        UacLauncher.quoteWindowsArgument(r'C:\My Net\data'),
        r'"C:\My Net\data"',
      );
      expect(UacLauncher.quoteWindowsArgument(r'a"b'), r'"a\"b"');
    });
  });
}
