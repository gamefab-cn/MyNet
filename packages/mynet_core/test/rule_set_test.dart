import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('RuleSetService', () {
    late Directory temp;
    late Directory rulesDir;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('mynet_ruleset_test_');
      rulesDir = Directory(p.join(temp.path, 'rule-sets'));
    });

    tearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('downloads a JSON source rule-set and caches it locally', () async {
      final body = utf8.encode(
        '{"version":3,"rules":[{"domain_suffix":["example.org"]}]}',
      );
      final service = RuleSetService(
        client: MockClient((request) async {
          expect(request.url.toString(), 'https://rules.example/test.json');
          return http.Response.bytes(body, 200);
        }),
      );
      final entry = RuleSetEntry(
        id: 'rs_source',
        name: 'Source',
        url: 'https://rules.example/test.json',
      );
      final updated = await service.update(entry, ruleSetsDir: rulesDir);
      expect(updated.format, 'source');
      expect(updated.lastError, isNull);
      expect(updated.lastUpdatedAt, isNotNull);
      expect(updated.sha256, hasLength(64));
      final cached = File(p.join(rulesDir.path, 'rs_source.json'));
      expect(cached.existsSync(), isTrue);
      expect(cached.readAsBytesSync(), body);
      service.close();
    });

    test('recognises binary .srs payloads', () async {
      final bytes = <int>[0x53, 0x52, 0x53, 0x02, 1, 2, 3, 4];
      final service = RuleSetService(
        client: MockClient((_) async => http.Response.bytes(bytes, 200)),
      );
      final entry = RuleSetEntry(
        id: 'rs_binary',
        name: 'Binary',
        url: 'https://rules.example/geosite.srs',
      );
      final updated = await service.update(entry, ruleSetsDir: rulesDir);
      expect(updated.format, 'binary');
      expect(
        File(p.join(rulesDir.path, 'rs_binary.srs')).readAsBytesSync(),
        bytes,
      );
      service.close();
    });

    test('rejects a hash mismatch and does not leave a cached file', () async {
      final service = RuleSetService(
        client: MockClient(
          (_) async => http.Response(
            '{"version":3,"rules":[{"domain_suffix":["example.org"]}]}',
            200,
          ),
        ),
      );
      final entry = RuleSetEntry(
        id: 'rs_bad_hash',
        name: 'BadHash',
        url: 'https://rules.example/test.json',
        sha256: '0' * 64,
      );
      await expectLater(
        service.update(entry, ruleSetsDir: rulesDir),
        throwsA(isA<RuleSetException>()),
      );
      expect(entry.lastError, contains('SHA-256'));
      expect(
        File(p.join(rulesDir.path, 'rs_bad_hash.json')).existsSync(),
        isFalse,
      );
      service.close();
    });

    test('rejects unknown payload formats', () async {
      final service = RuleSetService(
        client: MockClient((_) async => http.Response('not a rule-set', 200)),
      );
      final entry = RuleSetEntry(
        id: 'rs_unknown',
        name: 'Unknown',
        url: 'https://rules.example/download',
      );
      await expectLater(
        service.update(entry, ruleSetsDir: rulesDir),
        throwsA(isA<RuleSetException>()),
      );
      service.close();
    });
  });

  group('compiled local rule-sets', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('mynet_ruleset_compile_');
      Directory(p.join(temp.path, 'rule-sets')).createSync(recursive: true);
    });

    tearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('references a local source rule-set and passes the helper guard', () {
      final entry = RuleSetEntry(
        id: 'rs_local',
        name: 'Local rules',
        url: 'https://rules.example/local.json',
        format: 'source',
      );
      final file = File(p.join(temp.path, 'rule-sets', 'rs_local.json'));
      file.writeAsStringSync(
        '{"version":3,"rules":[{"domain_suffix":["example.org"]}]}',
      );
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
        routing: RoutingConfig(
          rules: [
            RoutingRule(
              kind: RuleKind.ruleSet,
              value: entry.tag,
              action: RouteAction.proxy,
            ),
          ],
        ),
        dns: DnsConfig(),
        apiSecret: 'secret',
        ruleSets: [entry],
        ruleSetsDirectory: p.join(temp.path, 'rule-sets'),
      );
      final route = compiled.config['route'] as Map;
      final ruleSetRefs = route['rule_set'] as List;
      expect(ruleSetRefs, hasLength(1));
      expect((ruleSetRefs.single as Map)['type'], 'local');
      expect((ruleSetRefs.single as Map)['tag'], entry.tag);
      expect(
        ConfigGuard.validate(compiled.config, dataDir: temp.path),
        isEmpty,
      );

      final outside = File(p.join(temp.path, 'outside.json'))
        ..writeAsStringSync('{"version":3,"rules":[]}');
      final bad = Map<String, dynamic>.from(compiled.config);
      bad['route'] = <String, dynamic>{
        ...(route.cast<String, dynamic>()),
        'rule_set': [
          {
            'type': 'local',
            'tag': 'x',
            'format': 'source',
            'path': outside.path,
          },
        ],
      };
      expect(
        ConfigGuard.validate(bad, dataDir: temp.path).join(),
        contains('规则集目录'),
      );
    });
  });

  group('defaultRuleSetPresets', () {
    test('builds valid https .srs URLs for every preset and mirror source', () {
      expect(defaultRuleSetPresets, isNotEmpty);
      for (final preset in defaultRuleSetPresets) {
        for (final source in RuleSetMirrorSource.values) {
          final url = preset.buildUrl(source);
          final uri = Uri.tryParse(url);
          expect(uri, isNotNull, reason: url);
          expect(uri!.scheme, 'https', reason: url);
          expect(uri.path, endsWith('.srs'), reason: url);
        }
      }
    });
  });
}
