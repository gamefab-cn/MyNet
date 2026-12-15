import 'dart:convert';

import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

void main() {
  const parser = ShareLinkParser();

  test('parses VLESS Reality link', () {
    const link =
        'vless://11111111-1111-1111-1111-111111111111@example.com:443'
        '?encryption=none&security=reality&sni=www.microsoft.com&fp=chrome'
        '&pbk=public-key&sid=1234&flow=xtls-rprx-vision&type=tcp#My%20Node';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    expect(result.profiles, hasLength(1));
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.vless);
    expect(p.name, 'My Node');
    expect(p.uuid, '11111111-1111-1111-1111-111111111111');
    expect(p.flow, 'xtls-rprx-vision');
    expect(p.tls.enabled, isTrue);
    expect(p.tls.realityEnabled, isTrue);
    expect(p.tls.realityPublicKey, 'public-key');
    expect(p.tls.realityShortId, '1234');
    expect(p.tls.fingerprint, 'chrome');
    expect(p.sourceKey, isNotEmpty);
  });

  test('parses VLESS WebSocket link', () {
    const link =
        'vless://22222222-2222-2222-2222-222222222222@example.com:443'
        '?security=tls&type=ws&host=cdn.example.com&path=%2Fws'
        '&sni=cdn.example.com&alpn=h2,http%2F1.1#WS';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.transport.type, 'ws');
    expect(p.transport.path, '/ws');
    expect(p.transport.host, 'cdn.example.com');
    expect(p.tls.serverName, 'cdn.example.com');
    expect(p.tls.alpn, ['h2', 'http/1.1']);
  });

  test('parses VMess link', () {
    final map = {
      'v': '2',
      'ps': 'VMess Node',
      'add': 'example.com',
      'port': '443',
      'id': '33333333-3333-3333-3333-333333333333',
      'aid': '0',
      'scy': 'auto',
      'net': 'ws',
      'type': 'none',
      'host': 'cdn.example.com',
      'path': '/ws',
      'tls': 'tls',
      'sni': 'cdn.example.com',
    };
    final link = 'vmess://${base64.encode(utf8.encode(jsonEncode(map)))}';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.vmess);
    expect(p.name, 'VMess Node');
    expect(p.server, 'example.com');
    expect(p.uuid, '33333333-3333-3333-3333-333333333333');
    expect(p.security, 'auto');
    expect(p.transport.type, 'ws');
    expect(p.tls.enabled, isTrue);
    expect(p.tls.serverName, 'cdn.example.com');
  });

  test('parses Shadowsocks SIP002 link', () {
    final userInfo = base64Url
        .encode(utf8.encode('aes-256-gcm:super-secret'))
        .replaceAll('=', '');
    final link = 'ss://$userInfo@example.com:8388#SS%20Node';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.shadowsocks);
    expect(p.method, 'aes-256-gcm');
    expect(p.password, 'super-secret');
    expect(p.port, 8388);
    expect(p.name, 'SS Node');
  });

  test('parses Trojan link with WebSocket transport', () {
    const link =
        'trojan://password@example.com:443?security=tls&sni=example.com'
        '&type=ws&host=cdn.example.com&path=%2Ftrojan#Trojan';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.trojan);
    expect(p.password, 'password');
    expect(p.transport.type, 'ws');
    expect(p.tls.enabled, isTrue);
  });

  test('parses Hysteria2 link', () {
    const link =
        'hysteria2://pass@example.com:443?obfs=salamander&obfs-password=secret'
        '&sni=example.com&insecure=1#HY2';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.hysteria2);
    expect(p.password, 'pass');
    expect(p.obfs, 'salamander');
    expect(p.obfsPassword, 'secret');
    expect(p.tls.insecure, isTrue);
    expect(p.name, 'HY2');
  });

  test('parses TUIC link', () {
    const link =
        'tuic://uuid-1:pass@example.com:443?congestion_control=bbr'
        '&udp_relay_mode=native&alpn=h3&sni=example.com#TUIC';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.tuic);
    expect(p.uuid, 'uuid-1');
    expect(p.password, 'pass');
    expect(p.congestionControl, 'bbr');
    expect(p.udpRelayMode, 'native');
    expect(p.tls.alpn, ['h3']);
  });

  test('decodes a base64 subscription with multiple links', () {
    const text = '''
vless://uuid@example.com:443?security=tls&sni=example.com#One
trojan://pass@example.net:443?sni=example.net#Two
''';
    final subscription = base64.encode(utf8.encode(text));
    final result = parser.parseText(subscription);
    expect(result.issues, isEmpty);
    expect(result.profiles, hasLength(2));
    expect(result.profiles.map((e) => e.protocol), [
      ProxyProtocol.vless,
      ProxyProtocol.trojan,
    ]);
  });

  test('parses SSR link', () {
    String b64(String value) =>
        base64Url.encode(utf8.encode(value)).replaceAll('=', '');
    final main =
        '198.51.100.10:8388:auth_aes128_md5:aes-256-cfb:tls1.2_ticket_auth:'
        '${b64('ssr-password')}';
    final query =
        'obfsparam=${b64('obfs.example.com')}'
        '&protoparam=${b64('12345')}'
        '&remarks=${b64('SSR Node')}';
    final payload = b64('$main/?$query');
    final result = parser.parseText('ssr://$payload');
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.ssr);
    expect(p.name, 'SSR Node');
    expect(p.server, '198.51.100.10');
    expect(p.port, 8388);
    expect(p.method, 'aes-256-cfb');
    expect(p.password, 'ssr-password');
    expect(p.ssrProtocol, 'auth_aes128_md5');
    expect(p.ssrProtocolParam, '12345');
    expect(p.ssrObfs, 'tls1.2_ticket_auth');
    expect(p.ssrObfsParam, 'obfs.example.com');
  });

  test('parses Hysteria v1 link', () {
    const link =
        'hysteria://example.com:443?protocol=udp&auth=secret&peer=example.com'
        '&insecure=1&upmbps=100&downmbps=200&alpn=hysteria'
        '&obfs=xplus&obfsParam=obfspassword#HY1';
    final result = parser.parseText(link);
    expect(result.issues, isEmpty);
    final p = result.profiles.single;
    expect(p.protocol, ProxyProtocol.hysteria1);
    expect(p.name, 'HY1');
    expect(p.password, 'secret');
    expect(p.upMbps, 100);
    expect(p.downMbps, 200);
    expect(p.hysteriaProtocol, 'udp');
    expect(p.hysteriaObfs, 'obfspassword');
    expect(p.tls.enabled, isTrue);
    expect(p.tls.insecure, isTrue);
    expect(p.tls.serverName, 'example.com');
    expect(p.tls.alpn, ['hysteria']);
  });

  test('keeps valid links when another scheme is unsupported', () {
    const text = '''
wireguard://key@example.com:51820#WG
tuic://uuid:pass@example.com:443?sni=example.com#OK
''';
    final result = parser.parseText(text);
    expect(result.profiles, hasLength(1));
    expect(result.issues, hasLength(1));
    expect(result.issues.single.message, contains('不支持'));
  });

  test('source key is stable and ignores display metadata', () {
    const link =
        'vless://uuid@example.com:443?security=tls&sni=example.com#First';
    final a = parser.parseText(link).profiles.single;
    final b = parser
        .parseText(link.replaceFirst('#First', '#Renamed'))
        .profiles
        .single;
    expect(a.sourceKey, b.sourceKey);
    expect(a.id, isNot(b.id));
  });
}
