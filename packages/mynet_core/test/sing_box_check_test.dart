import 'dart:convert';
import 'dart:io';

import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'test_fixtures.dart';

void main() {
  final core = File(
    p.normalize(
      p.join(
        Directory.current.path,
        '..',
        '..',
        'tooling',
        'sing-box-1.14.9',
        'sing-box-1.14.9-windows-amd64',
        'sing-box.exe',
      ),
    ),
  );

  test('all compiled golden configurations pass sing-box check', () async {
    if (!core.existsSync()) {
      markTestSkipped('sing-box binary not present in tooling/');
      return;
    }
    final temp = Directory.systemTemp.createTempSync('mynet_sbcheck_');
    addTearDown(() => temp.deleteSync(recursive: true));
    const compiler = ConfigCompiler();
    final profiles = [
      testVless(),
      testVmess(),
      testShadowsocks(),
      testTrojan(),
      testHysteria2(),
      testTuic(),
    ];
    final cases = <String, CompiledConfig>{};
    for (final profile in profiles) {
      for (final proxyMode in ProxyMode.values) {
        final settings = AppSettings(
          activeProfileId: profile.id,
          routingMode: RoutingMode.rule,
          proxyMode: proxyMode,
        );
        cases['${profile.protocol.name}-${proxyMode.wire}'] = compiler.compile(
          settings: settings,
          profiles: profiles,
          routing: RoutingConfig(
            rules: [
              RoutingRule(
                kind: RuleKind.domainSuffix,
                value: 'example.org',
                action: RouteAction.direct,
              ),
              RoutingRule(
                kind: RuleKind.ipCidr,
                value: '10.0.0.0/8,192.168.0.0/16',
                action: RouteAction.block,
              ),
              RoutingRule(
                kind: RuleKind.processName,
                value: 'chrome.exe',
                action: RouteAction.proxy,
              ),
            ],
          ),
          dns: DnsConfig(),
          apiSecret: 'integration-secret',
        );
      }
      cases['${profile.protocol.name}-global'] = compiler.compile(
        settings: AppSettings(
          activeProfileId: profile.id,
          routingMode: RoutingMode.global,
        ),
        profiles: profiles,
        routing: RoutingConfig(),
        dns: DnsConfig(),
        apiSecret: 'integration-secret',
      );
    }
    cases['direct'] = compiler.compile(
      settings: AppSettings(routingMode: RoutingMode.direct),
      profiles: profiles,
      routing: RoutingConfig(),
      dns: DnsConfig(),
      apiSecret: 'integration-secret',
    );
    for (final entry in cases.entries) {
      final file = File(p.join(temp.path, '${entry.key}.json'));
      file.writeAsStringSync(entry.value.json);
      final result = await Process.run(core.path, [
        'check',
        '-c',
        file.path,
        '--disable-color',
      ]);
      expect(
        result.exitCode,
        0,
        reason:
            '${entry.key}: ${result.stdout}\n${result.stderr}\n'
            '${const JsonEncoder.withIndent('  ').convert(entry.value.config)}',
      );
      if (entry.key.contains('-tun')) {
        expect(ConfigGuard.validate(entry.value.config), isEmpty);
      }
    }
  });

  test('batch latency probe config passes sing-box check', () async {
    const compiler = ConfigCompiler();
    final disabled = testShadowsocks()
      ..id = 'disabled-ss'
      ..enabled = false;
    final ssr = ProxyProfile(
      id: 'ssr-node',
      name: 'SSR',
      protocol: ProxyProtocol.ssr,
      server: '127.0.0.1',
      port: 8388,
      method: 'aes-256-cfb',
      password: 'pw',
    );
    final native = [
      testVless(),
      testVmess(),
      testShadowsocks(),
      testTrojan(),
      testHysteria2(),
      testTuic(),
    ];
    final probe = compiler.compileLatencyProbe(
      profiles: [...native, disabled, ssr],
      dns: DnsConfig(),
      mixedPort: 18090,
      apiPort: 19099,
      apiSecret: 'probe-secret',
    );
    expect(probe.tagByProfileId.length, native.length);
    expect(probe.tagByProfileId.containsKey('disabled-ss'), isFalse);
    expect(probe.tagByProfileId.containsKey('ssr-node'), isFalse);

    if (!core.existsSync()) {
      markTestSkipped('sing-box binary not present in tooling/');
      return;
    }
    final temp = Directory.systemTemp.createTempSync('mynet_probe_check_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File(p.join(temp.path, 'probe.json'))
      ..writeAsStringSync(probe.compiled.json);
    final result = await Process.run(core.path, [
      'check',
      '-c',
      file.path,
      '--disable-color',
    ]);
    expect(
      result.exitCode,
      0,
      reason: '${result.stdout}\n${result.stderr}\n${probe.compiled.json}',
    );
  });
}
