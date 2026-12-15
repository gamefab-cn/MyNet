import 'dart:convert';
import 'dart:io';

import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('compiles SSR node for the local Mihomo upstream', () {
    final profile = ProxyProfile(
      id: 'ssr-1',
      name: 'SSR',
      protocol: ProxyProtocol.ssr,
      server: 'ssr.example.com',
      port: 8388,
      method: 'aes-256-cfb',
      password: 'ssr-pass',
      ssrProtocol: 'auth_aes128_md5',
      ssrProtocolParam: '12345',
      ssrObfs: 'tls1.2_ticket_auth',
      ssrObfsParam: 'obfs.example.com',
    );
    final config = const MihomoConfigCompiler().compile(
      profile: profile,
      mixedPort: 17891,
      apiPort: 19091,
      apiSecret: 'test-secret',
    );
    expect(config['mixed-port'], 17891);
    expect(config['allow-lan'], isFalse);
    expect(config['external-controller'], '127.0.0.1:19091');
    final proxy = (config['proxies'] as List).single as Map;
    expect(proxy['type'], 'ssr');
    expect(proxy['cipher'], 'aes-256-cfb');
    expect(proxy['protocol'], 'auth_aes128_md5');
    expect(proxy['protocol-param'], '12345');
    expect(proxy['obfs'], 'tls1.2_ticket_auth');
    expect(proxy['obfs-param'], 'obfs.example.com');
    expect(config['rules'], ['MATCH,MYNET_UPSTREAM']);
  });

  test('compiles Hysteria v1 node with server override and preserved SNI', () {
    final profile = ProxyProfile(
      id: 'hy1-1',
      name: 'HY1',
      protocol: ProxyProtocol.hysteria1,
      server: 'edge.example.com',
      port: 443,
      password: 'auth-secret',
      upMbps: 30,
      downMbps: 200,
      hysteriaObfs: 'xplus-password',
      tls: ProfileTls(
        enabled: true,
        serverName: 'edge.example.com',
        insecure: true,
        alpn: ['hysteria'],
      ),
    );
    final config = const MihomoConfigCompiler().compile(
      profile: profile,
      mixedPort: 17892,
      apiPort: 19092,
      apiSecret: 'secret',
      serverAddressOverride: '203.0.113.9',
    );
    final proxy = (config['proxies'] as List).single as Map;
    expect(proxy['type'], 'hysteria');
    expect(proxy['server'], '203.0.113.9');
    expect(proxy['sni'], 'edge.example.com');
    expect(proxy['auth-str'], 'auth-secret');
    expect(proxy['up'], '30 Mbps');
    expect(proxy['down'], '200 Mbps');
    expect(proxy['obfs'], 'xplus-password');
    expect(proxy['alpn'], ['hysteria']);
    expect(proxy['skip-cert-verify'], isTrue);
  });

  test('generated upstream configurations pass mihomo -t', () async {
    final mihomo = File(
      p.normalize(
        p.join(
          Directory.current.path,
          '..',
          '..',
          'tooling',
          'mihomo-1.19.35',
          'mihomo-windows-amd64-compatible.exe',
        ),
      ),
    );
    if (!mihomo.existsSync()) {
      markTestSkipped('mihomo binary not present in tooling/');
      return;
    }
    final temp = Directory.systemTemp.createTempSync('mynet_mihomo_check_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final ssr = ProxyProfile(
      id: 'ssr-check',
      name: 'SSR',
      protocol: ProxyProtocol.ssr,
      server: '127.0.0.1',
      port: 18388,
      method: 'aes-256-cfb',
      password: 'test',
    );
    final hy1 = ProxyProfile(
      id: 'hy1-check',
      name: 'HY1',
      protocol: ProxyProtocol.hysteria1,
      server: 'example.com',
      port: 443,
      password: 'test',
      upMbps: 100,
      downMbps: 100,
      tls: ProfileTls(enabled: true, serverName: 'example.com', insecure: true),
    );
    for (final entry in [ssr, hy1]) {
      final config = const MihomoConfigCompiler().compile(
        profile: entry,
        mixedPort: 17891,
        apiPort: 19091,
        apiSecret: 'secret',
      );
      final file = File(p.join(temp.path, '${entry.id}.json'));
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(config),
      );
      final result = await Process.run(mihomo.path, [
        '-t',
        '-f',
        file.path,
        '-d',
        temp.path,
      ]);
      expect(
        result.exitCode,
        0,
        reason:
            '${result.stdout}\n${result.stderr}\n${file.readAsStringSync()}',
      );
    }
  });
}
