import 'dart:convert';

import '../models/proxy_profile.dart';

/// Compiles a single SSR / Hysteria v1 node into a local-only Mihomo
/// configuration. Sing-box owns routing, DNS, TUN and the Clash API; Mihomo is
/// only the SOCKS5 upstream for protocols sing-box cannot speak.
class MihomoConfigCompiler {
  const MihomoConfigCompiler();

  Map<String, dynamic> compile({
    required ProxyProfile profile,
    required int mixedPort,
    required int apiPort,
    required String apiSecret,
    String? serverAddressOverride,
  }) {
    if (profile.protocol != ProxyProtocol.ssr &&
        profile.protocol != ProxyProtocol.hysteria1) {
      throw ArgumentError('Mihomo upstream only supports SSR and Hysteria v1');
    }
    if (mixedPort < 1 || mixedPort > 65535 || apiPort < 1 || apiPort > 65535) {
      throw ArgumentError('Invalid Mihomo ports');
    }
    final proxy = _proxy(profile, serverAddressOverride);
    final config = <String, dynamic>{
      'mixed-port': mixedPort,
      'allow-lan': false,
      'bind-address': '127.0.0.1',
      'mode': 'rule',
      'log-level': 'warning',
      'ipv6': true,
      'geo-auto-update': false,
      'external-controller': '127.0.0.1:$apiPort',
      'secret': apiSecret,
      'proxies': [proxy],
      'proxy-groups': [
        {
          'name': 'MYNET_UPSTREAM',
          'type': 'select',
          'proxies': ['MyNetNode'],
        },
      ],
      'rules': ['MATCH,MYNET_UPSTREAM'],
    };
    return config;
  }

  String encode(Map<String, dynamic> config) {
    return const JsonEncoder.withIndent('  ').convert(config);
  }

  Map<String, dynamic> _proxy(ProxyProfile profile, String? serverOverride) {
    final server = (serverOverride != null && serverOverride.trim().isNotEmpty)
        ? serverOverride.trim()
        : profile.server;
    final proxy = <String, dynamic>{
      'name': 'MyNetNode',
      'type': profile.protocol == ProxyProtocol.ssr ? 'ssr' : 'hysteria',
      'server': server,
      'port': profile.port,
    };
    if (profile.protocol == ProxyProtocol.ssr) {
      proxy
        ..['cipher'] = profile.method
        ..['password'] = profile.password
        ..['protocol'] = profile.ssrProtocol
        ..['obfs'] = profile.ssrObfs
        ..['udp'] = true;
      if (profile.ssrProtocolParam.isNotEmpty) {
        proxy['protocol-param'] = profile.ssrProtocolParam;
      }
      if (profile.ssrObfsParam.isNotEmpty) {
        proxy['obfs-param'] = profile.ssrObfsParam;
      }
    } else {
      final sni = profile.tls.serverName.isNotEmpty
          ? profile.tls.serverName
          : profile.server;
      proxy
        ..['auth-str'] = profile.password
        ..['protocol'] = profile.hysteriaProtocol
        ..['up'] = '${profile.upMbps} Mbps'
        ..['down'] = '${profile.downMbps} Mbps'
        ..['sni'] = sni
        ..['skip-cert-verify'] = profile.tls.insecure;
      if (profile.hysteriaObfs.isNotEmpty) {
        proxy['obfs'] = profile.hysteriaObfs;
      }
      if (profile.hysteriaPorts.isNotEmpty) {
        proxy['ports'] = profile.hysteriaPorts;
      }
      if (profile.tls.alpn.isNotEmpty) {
        proxy['alpn'] = List<String>.from(profile.tls.alpn);
      }
      if (profile.tls.fingerprint.isNotEmpty) {
        proxy['fingerprint'] = profile.tls.fingerprint;
      }
    }
    return proxy;
  }
}
