import 'package:mynet_core/mynet_core.dart';

ProxyProfile testVless() {
  return ProxyProfile(
    id: 'vless-1',
    name: 'VLESS Reality',
    protocol: ProxyProtocol.vless,
    server: 'example.com',
    port: 443,
    uuid: '11111111-1111-1111-1111-111111111111',
    flow: 'xtls-rprx-vision',
    transport: ProfileTransport(
      type: 'ws',
      path: '/ws',
      host: 'cdn.example.com',
    ),
    tls: ProfileTls(
      enabled: true,
      serverName: 'www.microsoft.com',
      fingerprint: 'chrome',
      realityEnabled: true,
      realityPublicKey: 'mdDIukyd0dgL0E10jPpJQID4qPzeyqBk5oYEBYCa2yM',
      realityShortId: '1234',
    ),
  );
}

ProxyProfile testVmess() {
  return ProxyProfile(
    id: 'vmess-1',
    name: 'VMess',
    protocol: ProxyProtocol.vmess,
    server: 'vmess.example.com',
    port: 443,
    uuid: '22222222-2222-2222-2222-222222222222',
    security: 'auto',
    alterId: 0,
    transport: ProfileTransport(type: 'grpc', serviceName: 'grpc-svc'),
    tls: ProfileTls(enabled: true, serverName: 'vmess.example.com'),
  );
}

ProxyProfile testShadowsocks() {
  return ProxyProfile(
    id: 'ss-1',
    name: 'SS',
    protocol: ProxyProtocol.shadowsocks,
    server: 'ss.example.com',
    port: 8388,
    method: 'aes-256-gcm',
    password: 'password',
  );
}

ProxyProfile testTrojan() {
  return ProxyProfile(
    id: 'trojan-1',
    name: 'Trojan',
    protocol: ProxyProtocol.trojan,
    server: 'trojan.example.com',
    port: 443,
    password: 'password',
    transport: ProfileTransport(
      type: 'ws',
      path: '/trojan',
      host: 'cdn.example.com',
    ),
    tls: ProfileTls(enabled: true, serverName: 'trojan.example.com'),
  );
}

ProxyProfile testHysteria2() {
  return ProxyProfile(
    id: 'hy2-1',
    name: 'Hysteria2',
    protocol: ProxyProtocol.hysteria2,
    server: 'hy2.example.com',
    port: 443,
    password: 'password',
    obfs: 'salamander',
    obfsPassword: 'obfs-password',
    tls: ProfileTls(enabled: true, serverName: 'hy2.example.com'),
  );
}

ProxyProfile testTuic() {
  return ProxyProfile(
    id: 'tuic-1',
    name: 'TUIC',
    protocol: ProxyProtocol.tuic,
    server: 'tuic.example.com',
    port: 443,
    uuid: '33333333-3333-3333-3333-333333333333',
    password: 'password',
    tls: ProfileTls(
      enabled: true,
      serverName: 'tuic.example.com',
      alpn: ['h3'],
    ),
  );
}
