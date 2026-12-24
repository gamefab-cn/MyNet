import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

import 'test_fixtures.dart';

void main() {
  const compiler = ConfigCompiler();

  CompiledConfig compile({
    required AppSettings settings,
    List<ProxyProfile>? profiles,
    RoutingConfig? routing,
    DnsConfig? dns,
  }) {
    return compiler.compile(
      settings: settings,
      profiles: profiles ?? [testVless()],
      routing: routing ?? RoutingConfig(),
      dns: dns ?? DnsConfig(),
      apiSecret: 'test-secret',
    );
  }

  test('direct mode works without an active profile', () {
    final settings = AppSettings(routingMode: RoutingMode.direct);
    final compiled = compile(settings: settings, profiles: []);
    final config = compiled.config;
    expect(config['outbounds'], [
      {'type': 'direct', 'tag': 'direct'},
      {
        'type': 'direct',
        'tag': 'direct-local',
        'domain_resolver': 'dns-local',
      },
    ]);
    expect((config['route'] as Map)['final'], 'direct-local');
    expect((config['dns'] as Map)['final'], 'dns-direct');
  });

  test('requires an active enabled profile for proxy modes', () {
    expect(
      () => compiler.compile(
        settings: AppSettings(routingMode: RoutingMode.global),
        profiles: [testVless()],
        routing: RoutingConfig(),
        dns: DnsConfig(),
        apiSecret: 'secret',
      ),
      throwsA(isA<ConfigCompileException>()),
    );
  });

  test(
    'system proxy rule mode includes DNS, sniff, reject action and user rules',
    () {
      final profile = testVless();
      final settings = AppSettings(
        activeProfileId: profile.id,
        routingMode: RoutingMode.rule,
      );
      final routing = RoutingConfig(
        rules: [
          RoutingRule(
            kind: RuleKind.domainSuffix,
            value: 'example.org,example.net',
            action: RouteAction.direct,
          ),
          RoutingRule(
            kind: RuleKind.port,
            value: '443',
            action: RouteAction.block,
          ),
          RoutingRule(
            kind: RuleKind.processName,
            value: 'curl.exe',
            action: RouteAction.proxy,
          ),
        ],
      );
      final compiled = compile(
        settings: settings,
        profiles: [profile],
        routing: routing,
      );
      final config = compiled.config;
      final route = config['route'] as Map;
      final rules = route['rules'] as List;
      expect(rules[0], {'action': 'sniff'});
      expect(rules[1], {'ip_is_private': true, 'outbound': 'direct'});
      expect(rules[2], {
        'domain_suffix': ['example.org', 'example.net'],
        'outbound': 'direct-local',
      });
      expect(rules[3], {'port': 443, 'action': 'reject'});
      expect(rules[4], {
        'domain_suffix': ConfigCompiler.localDomainSuffixes,
        'outbound': 'direct-local',
      });
      expect(rules, hasLength(5)); // process rule ignored in system proxy mode
      final dns = config['dns'] as Map;
      final dnsServers = dns['servers'] as List;
      expect(dnsServers.any((e) => e['tag'] == 'dns-local'), isTrue);
      final dnsRules = dns['rules'] as List;
      expect(
        (dnsRules.first as Map)['domain_suffix'],
        containsAll(['local', 'example.org', 'example.net']),
      );
      expect((dnsRules.first as Map)['server'], 'dns-local');
      expect(compiled.warnings.join(), contains('无法按进程分流'));
      expect(
        (config['outbounds'] as List).any((e) => e['tag'] == 'block'),
        isFalse,
      );
      expect((config['inbounds'] as List).first['type'], 'mixed');
      expect((config['inbounds'] as List), hasLength(1));
    },
  );

  test(
    'normalizes domains, plain IPs, multi-ports and inserts resolve before IP rules',
    () {
      final profile = testVless();
      final settings = AppSettings(
        activeProfileId: profile.id,
        routingMode: RoutingMode.rule,
      );
      final routing = RoutingConfig(
        rules: [
          RoutingRule(
            kind: RuleKind.domainSuffix,
            value: 'https://Example.COM:443/path?x=1，*.Foo.Org',
            action: RouteAction.direct,
          ),
          RoutingRule(
            kind: RuleKind.ipCidr,
            value: '1.1.1.1，10.0.0.0/8',
            action: RouteAction.direct,
          ),
          RoutingRule(
            kind: RuleKind.port,
            value: '80, 443',
            action: RouteAction.proxy,
          ),
        ],
      );
      final compiled = compile(
        settings: settings,
        profiles: [profile],
        routing: routing,
      );
      final rules = (compiled.config['route'] as Map)['rules'] as List;
      expect(rules[0], {'action': 'sniff'});
      expect(rules[1], {'ip_is_private': true, 'outbound': 'direct'});
      expect(rules[2], {
        'domain_suffix': ['example.com', 'foo.org'],
        'outbound': 'direct-local',
      });
      expect(rules[3], {'action': 'resolve', 'server': 'dns-direct'});
      expect(rules[4], {
        'ip_cidr': ['1.1.1.1/32', '10.0.0.0/8'],
        'outbound': 'direct-local',
      });
      expect(rules[5], {
        'port': [80, 443],
        'outbound': 'proxy',
      });
      expect(rules[6], {
        'domain_suffix': ConfigCompiler.localDomainSuffixes,
        'outbound': 'direct-local',
      });
    },
  );

  test('TUN mode adds tun inbound and DNS hijack rules first', () {
    final profile = testVless();
    final settings = AppSettings(
      activeProfileId: profile.id,
      proxyMode: ProxyMode.tun,
      routingMode: RoutingMode.rule,
    );
    final routing = RoutingConfig(
      rules: [
        RoutingRule(
          kind: RuleKind.processName,
          value: 'chrome.exe',
          action: RouteAction.proxy,
        ),
      ],
    );
    final compiled = compile(
      settings: settings,
      profiles: [profile],
      routing: routing,
    );
    final config = compiled.config;
    final inbounds = config['inbounds'] as List;
    expect(inbounds.map((e) => e['type']), ['mixed', 'tun']);
    final tun = inbounds[1] as Map;
    expect(tun['auto_route'], isTrue);
    expect(tun['strict_route'], isTrue);
    expect(tun['stack'], 'system');
    final rules = (config['route'] as Map)['rules'] as List;
    expect(rules[0], {'action': 'sniff'});
    expect(rules[1], {'protocol': 'dns', 'action': 'hijack-dns'});
    expect(rules[3], {'process_name': 'chrome.exe', 'outbound': 'proxy'});
    expect((config['route'] as Map)['find_process'], isTrue);
    expect(ConfigGuard.validate(config), isEmpty);
  });

  test('builds protocol-specific outbound fields', () {
    final settings = AppSettings(
      activeProfileId: 'x',
      routingMode: RoutingMode.global,
    );
    final profiles = [
      testVless(),
      testVmess(),
      testShadowsocks(),
      testTrojan(),
      testHysteria2(),
      testTuic(),
    ];
    for (final profile in profiles) {
      final compiled = compile(
        settings: AppSettings(
          activeProfileId: profile.id,
          routingMode: RoutingMode.global,
        ),
        profiles: profiles,
      );
      final outbound = (compiled.config['outbounds'] as List).first as Map;
      expect((outbound['type'] as String), profile.protocol.name);
      expect(outbound['tag'], 'proxy');
      expect(outbound['server'], profile.server);
      expect(outbound['server_port'], profile.port);
    }
    // The settings variable above is only used to keep the test readable.
    expect(settings.routingMode, RoutingMode.global);
  });

  test('render vless reality fields', () {
    final profile = testVless();
    final compiled = compile(
      settings: AppSettings(
        activeProfileId: profile.id,
        routingMode: RoutingMode.global,
      ),
    );
    final outbound = (compiled.config['outbounds'] as List).first as Map;
    final tls = outbound['tls'] as Map;
    expect(tls['server_name'], 'www.microsoft.com');
    expect((tls['utls'] as Map)['fingerprint'], 'chrome');
    expect(
      (tls['reality'] as Map)['public_key'],
      'mdDIukyd0dgL0E10jPpJQID4qPzeyqBk5oYEBYCa2yM',
    );
    expect((outbound['transport'] as Map)['type'], 'ws');
  });

  test('androidVpn omits interface_name, adds exclude_package and rejects SSR', () {
    final profile = testVless();
    final settings = AppSettings(
      activeProfileId: profile.id,
      routingMode: RoutingMode.rule,
      proxyMode: ProxyMode.systemProxy,
      androidExcludePackages: ['com.example.bank', 'com.android.vending'],
    );
    final compiled = compiler.compile(
      settings: settings,
      profiles: [profile],
      routing: RoutingConfig(),
      dns: DnsConfig(),
      apiSecret: 'android-secret',
      androidVpn: true,
    );
    final inbounds = compiled.config['inbounds'] as List;
    final tun = inbounds.firstWhere((e) => e['type'] == 'tun') as Map;
    expect(tun.containsKey('interface_name'), isFalse);
    expect(tun['stack'], 'gvisor');
    expect(tun['address'], ['172.19.0.1/30']);
    expect(tun['exclude_package'], ['com.example.bank', 'com.android.vending']);
    final androidDnsServers = (compiled.config['dns'] as Map)['servers'] as List;
    expect(androidDnsServers.any((e) => e['tag'] == 'dns-local'), isFalse);

    final mixedCompiled = compiler.compile(
      settings: AppSettings(
        activeProfileId: profile.id,
        routingMode: RoutingMode.global,
        tun: TunSettings(stack: 'mixed'),
      ),
      profiles: [profile],
      routing: RoutingConfig(),
      dns: DnsConfig(strategy: 'prefer_ipv4'),
      apiSecret: 'android-secret',
      androidVpn: true,
    );
    final mixedTun = (mixedCompiled.config['inbounds'] as List).firstWhere(
      (e) => e['type'] == 'tun',
    ) as Map;
    expect(mixedTun['stack'], 'mixed');
    expect(mixedTun['address'], ['172.19.0.1/30', 'fdfe:dcba:9876::1/126']);

    final ssr = ProxyProfile(
      id: 'ssr-1',
      name: 'SSR',
      protocol: ProxyProtocol.ssr,
      server: '1.2.3.4',
      port: 8388,
      method: 'aes-256-cfb',
      password: 'pw',
    );
    expect(
      () => compiler.compile(
        settings: AppSettings(
          activeProfileId: ssr.id,
          routingMode: RoutingMode.global,
        ),
        profiles: [ssr],
        routing: RoutingConfig(),
        dns: DnsConfig(),
        apiSecret: 'android-secret',
        androidVpn: true,
      ),
      throwsA(isA<ConfigCompileException>()),
    );
  });
}
