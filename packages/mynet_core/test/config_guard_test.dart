import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

void main() {
  test('accepts a compiler-generated TUN config', () {
    final profile = ProxyProfile(
      id: 'p',
      name: 'p',
      protocol: ProxyProtocol.vless,
      server: 'example.com',
      port: 443,
      uuid: 'uuid',
      tls: ProfileTls(enabled: true, serverName: 'example.com'),
    );
    final compiled = const ConfigCompiler().compile(
      settings: AppSettings(
        activeProfileId: 'p',
        routingMode: RoutingMode.rule,
        proxyMode: ProxyMode.tun,
      ),
      profiles: [profile],
      routing: RoutingConfig(),
      dns: DnsConfig(),
      apiSecret: 'secret',
    );
    expect(ConfigGuard.validate(compiled.config), isEmpty);
  });

  test(
    'rejects unexpected top-level, inbound, experimental and file outputs',
    () {
      final bad = <String, dynamic>{
        'services': [],
        'inbounds': [
          {'type': 'mixed', 'listen': '0.0.0.0'},
          {'type': 'tun'},
          {'type': 'socks'},
        ],
        'outbounds': [
          {'type': 'ssh'},
        ],
        'route': {'rule_set': []},
        'experimental': {
          'clash_api': {
            'external_controller': '0.0.0.0:9090',
            'external_ui': 'ui',
          },
        },
        'log': {'output': r'C:\Windows\System32\evil.log'},
      };
      final errors = ConfigGuard.validate(bad);
      expect(errors.any((e) => e.contains('services')), isTrue);
      expect(errors.any((e) => e.contains('mixed inbound')), isTrue);
      expect(errors.any((e) => e.contains('socks')), isTrue);
      expect(errors.any((e) => e.contains('outbound 类型')), isTrue);
      expect(errors.any((e) => e.contains('rule_set')), isTrue);
      expect(errors.any((e) => e.contains('clash_api')), isTrue);
      expect(errors.any((e) => e.contains('external_ui')), isTrue);
      expect(errors.any((e) => e.contains('log.output')), isTrue);
    },
  );

  test('requires exactly one tun inbound', () {
    final config = {
      'inbounds': [
        {'type': 'mixed', 'listen': '127.0.0.1'},
      ],
      'outbounds': [
        {'type': 'direct'},
      ],
    };
    final errors = ConfigGuard.validate(config);
    expect(errors.join(), contains('恰好包含一个 tun'));
  });
}
