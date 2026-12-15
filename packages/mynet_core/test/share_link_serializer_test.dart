import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

import 'test_fixtures.dart';

void main() {
  const serializer = ShareLinkSerializer();
  const parser = ShareLinkParser();

  group('ShareLinkSerializer', () {
    test('round-trips all 8 supported protocols through ShareLinkParser', () {
      final profiles = [
        testVless(),
        testVmess(),
        testShadowsocks()
          ..plugin = 'obfs-local'
          ..pluginOpts = 'obfs=http;obfs-host=bing.com',
        testTrojan(),
        testHysteria2(),
        testTuic()..zeroRttHandshake = true,
        ProxyProfile(
          name: 'SSR 节点',
          protocol: ProxyProtocol.ssr,
          server: 'ssr.example.com',
          port: 8388,
          method: 'aes-256-cfb',
          password: 'ssr-password',
          ssrProtocol: 'auth_aes128_md5',
          ssrProtocolParam: '1234',
          ssrObfs: 'tls1.2_ticket_auth',
          ssrObfsParam: 'example.com',
        ),
        ProxyProfile(
          name: 'HY1 节点',
          protocol: ProxyProtocol.hysteria1,
          server: 'hy1.example.com',
          port: 443,
          password: 'hy1-auth-password',
          upMbps: 20,
          downMbps: 200,
          hysteriaProtocol: 'udp',
          hysteriaObfs: 'xplus-secret',
          hysteriaPorts: '20000-30000',
          tls: ProfileTls(enabled: true, serverName: 'hy1.example.com'),
        ),
      ];

      for (final original in profiles) {
        original.refreshSourceKey();
        final link = serializer.serialize(original);
        final parsed = parser.parseText(link);
        expect(
          parsed.issues,
          isEmpty,
          reason: 'Protocol ${original.protocol.name} failed for link: $link',
        );
        expect(parsed.profiles, hasLength(1));
        final roundTripped = parsed.profiles.single;
        expect(roundTripped.protocol, original.protocol);
        expect(roundTripped.server, original.server);
        expect(roundTripped.port, original.port);
        expect(roundTripped.name, original.displayName);
      }
    });

    test('brackets IPv6 servers in serialized URIs', () {
      final profile = ProxyProfile(
        name: 'IPv6 Node',
        protocol: ProxyProtocol.vless,
        server: '2001:db8::1',
        port: 443,
        uuid: '11111111-1111-1111-1111-111111111111',
        tls: ProfileTls(enabled: true, serverName: 'example.com'),
      );
      final link = serializer.serialize(profile);
      expect(link, contains('@[2001:db8::1]:443'));
      final parsed = parser.parseText(link);
      expect(parsed.issues, isEmpty);
      expect(parsed.profiles.single.server, '2001:db8::1');
    });
  });
}
