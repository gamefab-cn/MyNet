import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

import 'test_fixtures.dart';

void main() {
  const compiler = ConfigCompiler();

  test(
    'TUN fake-ip adds the fakeip server, DNS rules and route exclusions',
    () {
      final profile = testVless();
      final compiled = compiler.compile(
        settings: AppSettings(
          activeProfileId: profile.id,
          routingMode: RoutingMode.rule,
          proxyMode: ProxyMode.tun,
        ),
        profiles: [profile],
        routing: RoutingConfig(),
        dns: DnsConfig(),
        apiSecret: 'secret',
        tunExcludeAddresses: const ['203.0.113.9', '2001:db8::1'],
      );
      final dns = compiled.config['dns'] as Map;
      final servers = dns['servers'] as List;
      expect(
        servers.any((server) => (server as Map)['type'] == 'fakeip'),
        isTrue,
      );
      final rules = dns['rules'] as List;
      expect((rules[0] as Map)['server'], 'dns-local');
      expect(
        (rules[0] as Map)['domain_suffix'],
        ConfigCompiler.localDomainSuffixes,
      );
      expect((rules[1] as Map)['server'], 'dns-fakeip');
      expect((rules[1] as Map)['query_type'], ['A']);
      expect((rules[2] as Map)['action'], 'reject');
      final tun = (compiled.config['inbounds'] as List)[1] as Map;
      expect(tun['route_exclude_address'], [
        '203.0.113.9/32',
        '2001:db8::1/128',
      ]);
    },
  );

  test('fake-ip can be disabled', () {
    final profile = testVless();
    final compiled = compiler.compile(
      settings: AppSettings(
        activeProfileId: profile.id,
        routingMode: RoutingMode.rule,
        proxyMode: ProxyMode.tun,
      ),
      profiles: [profile],
      routing: RoutingConfig(),
      dns: DnsConfig().copyWith(fakeIpEnabled: false),
      apiSecret: 'secret',
    );
    final dns = compiled.config['dns'] as Map;
    final servers = dns['servers'] as List;
    expect(
      servers.any((server) => (server as Map)['type'] == 'fakeip'),
      isFalse,
    );
    final rules = (dns['rules'] as List?) ?? const [];
    expect(
      rules.any((rule) => (rule as Map)['server'] == 'dns-fakeip'),
      isFalse,
    );
  });

  test('SSR / Hysteria v1 use a loopback SOCKS upstream for sing-box', () {
    final profile = ProxyProfile(
      id: 'ssr-active',
      name: 'SSR',
      protocol: ProxyProtocol.ssr,
      server: 'ssr.example.com',
      port: 8388,
      method: 'aes-256-cfb',
      password: 'pass',
    );
    final compiled = compiler.compile(
      settings: AppSettings(
        activeProfileId: profile.id,
        routingMode: RoutingMode.global,
        proxyMode: ProxyMode.tun,
      ),
      profiles: [profile],
      routing: RoutingConfig(),
      dns: DnsConfig(),
      apiSecret: 'secret',
      upstreamPort: 17891,
    );
    final proxy = (compiled.config['outbounds'] as List).first as Map;
    expect(proxy['type'], 'socks');
    expect(proxy['server'], '127.0.0.1');
    expect(proxy['server_port'], 17891);
    expect(ConfigGuard.validate(compiled.config, dataDir: '.'), isEmpty);

    expect(
      () => compiler.compile(
        settings: AppSettings(
          activeProfileId: profile.id,
          routingMode: RoutingMode.global,
        ),
        profiles: [profile],
        routing: RoutingConfig(),
        dns: DnsConfig(),
        apiSecret: 'secret',
      ),
      throwsA(isA<ConfigCompileException>()),
    );
  });

  test('ConfigGuard rejects non-loopback SOCKS upstreams', () {
    expect(
      ConfigGuard.validate({
        'inbounds': [
          {'type': 'mixed', 'listen': '127.0.0.1'},
          {'type': 'tun'},
        ],
        'outbounds': [
          {'type': 'socks', 'server': '203.0.113.5', 'server_port': 1080},
        ],
      }).join(),
      contains('socks outbound'),
    );
  });
}
