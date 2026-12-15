import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

// A realistic multi-protocol Clash YAML subscription body.
const _clashYaml = r'''
proxies:
  - name: "VMess WS"
    type: vmess
    server: vmess.example.com
    port: 443
    uuid: 11111111-1111-1111-1111-111111111111
    alterId: 0
    cipher: auto
    tls: true
    servername: cdn.example.com
    skip-cert-verify: true
    network: ws
    ws-opts:
      path: /ws
      headers:
        Host: cdn.example.com
  - name: "VLESS Reality"
    type: vless
    server: vless.example.com
    port: 443
    uuid: 22222222-2222-2222-2222-222222222222
    tls: true
    servername: www.microsoft.com
    client-fingerprint: chrome
    flow: xtls-rprx-vision
    reality-opts:
      public-key: "mdDIukyd0dgL0E10jPpJQID4qPzeyqBk5oYEBYCa2yM"
      short-id: "1234"
  - name: "SSR Node"
    type: ssr
    server: ssr.example.com
    port: 8388
    cipher: aes-256-cfb
    password: "ssr-pass"
    protocol: auth_aes128_md5
    protocol-param: "12345"
    obfs: tls1.2_ticket_auth
    obfs-param: "obfs.example.com"
  - name: "HY1"
    type: hysteria
    server: hy1.example.com
    port: 443
    auth-str: "hy1-auth"
    up: "100 Mbps"
    down: "200 Mbps"
    protocol: udp
    sni: hy1.example.com
    skip-cert-verify: true
    obfs: xpluspass
  - name: "HY2"
    type: hysteria2
    server: hy2.example.com
    port: 443
    password: "hy2-pass"
    obfs: salamander
    obfs-password: "obfs-pass"
    sni: hy2.example.com
  - name: "TUIC"
    type: tuic
    server: tuic.example.com
    port: 443
    uuid: 33333333-3333-3333-3333-333333333333
    password: "tuic-pass"
    congestion-controller: bbr
    udp-relay-mode: native
    alpn: [h3]
    sni: tuic.example.com
    skip-cert-verify: true
  - name: "SS"
    type: ss
    server: ss.example.com
    port: 8388
    cipher: aes-256-gcm
    password: "ss-pass"
    plugin: obfs
    plugin-opts:
      mode: tls
      host: bing.com
  - name: "Unsupported WG"
    type: wireguard
    server: wg.example.com
    port: 51820
''';

void main() {
  const parser = ClashYamlParser();

  test('parses proxies for all supported protocols', () {
    final result = parser.parseText(_clashYaml);
    expect(result.issues, hasLength(1));
    expect(result.issues.single.message, contains('wireguard'));
    expect(result.profiles, hasLength(7));
    expect(result.profiles.map((p) => p.protocol), [
      ProxyProtocol.vmess,
      ProxyProtocol.vless,
      ProxyProtocol.ssr,
      ProxyProtocol.hysteria1,
      ProxyProtocol.hysteria2,
      ProxyProtocol.tuic,
      ProxyProtocol.shadowsocks,
    ]);
  });

  test('maps protocol fields correctly', () {
    final profiles = parser.parseText(_clashYaml).profiles;
    final vmess = profiles[0];
    expect(vmess.name, 'VMess WS');
    expect(vmess.tls.serverName, 'cdn.example.com');
    expect(vmess.tls.insecure, isTrue);
    expect(vmess.transport.type, 'ws');
    expect(vmess.transport.path, '/ws');
    expect(vmess.transport.host, 'cdn.example.com');

    final vless = profiles[1];
    expect(vless.flow, 'xtls-rprx-vision');
    expect(vless.tls.realityEnabled, isTrue);
    expect(vless.tls.realityShortId, '1234');
    expect(vless.tls.fingerprint, 'chrome');

    final ssr = profiles[2];
    expect(ssr.protocol, ProxyProtocol.ssr);
    expect(ssr.ssrProtocol, 'auth_aes128_md5');
    expect(ssr.ssrProtocolParam, '12345');
    expect(ssr.ssrObfs, 'tls1.2_ticket_auth');
    expect(ssr.ssrObfsParam, 'obfs.example.com');

    final hy1 = profiles[3];
    expect(hy1.protocol, ProxyProtocol.hysteria1);
    expect(hy1.password, 'hy1-auth');
    expect(hy1.upMbps, 100);
    expect(hy1.downMbps, 200);
    expect(hy1.hysteriaObfs, 'xpluspass');
    expect(hy1.tls.serverName, 'hy1.example.com');

    final ss = profiles[6];
    expect(ss.plugin, 'obfs-local');
    expect(ss.pluginOpts, 'obfs=tls;obfs-host=bing.com');
  });

  test('rejects a document without proxies', () {
    final result = parser.parseText(
      'mixed-port: 7890\nrules:\n  - MATCH,DIRECT\n',
    );
    expect(result.profiles, isEmpty);
    expect(result.issues.single.message, contains('proxies'));
  });

  test('content parser detects Clash YAML and share-link Base64', () {
    const contentParser = SubscriptionContentParser();
    expect(contentParser.parseText(_clashYaml).profiles, hasLength(7));
    // A share-link subscription containing "://" should not be mistaken for YAML.
    expect(
      contentParser
          .parseText(
            'vless://uuid@example.com:443?security=tls&sni=example.com#One',
          )
          .profiles,
      hasLength(1),
    );
  });
}
