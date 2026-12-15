import 'dart:convert';

import '../models/proxy_profile.dart';

/// Serializes [ProxyProfile] instances back into standard share link URIs
/// compatible with [ShareLinkParser].
class ShareLinkSerializer {
  const ShareLinkSerializer();

  String serialize(ProxyProfile profile) {
    return switch (profile.protocol) {
      ProxyProtocol.vless => _serializeVless(profile),
      ProxyProtocol.vmess => _serializeVmess(profile),
      ProxyProtocol.shadowsocks => _serializeShadowsocks(profile),
      ProxyProtocol.trojan => _serializeTrojan(profile),
      ProxyProtocol.hysteria2 => _serializeHysteria2(profile),
      ProxyProtocol.tuic => _serializeTuic(profile),
      ProxyProtocol.ssr => _serializeSsr(profile),
      ProxyProtocol.hysteria1 => _serializeHysteria1(profile),
    };
  }

  String _serializeVless(ProxyProfile profile) {
    final params = <String, String>{
      'encryption': 'none',
      'type': profile.transport.type == 'none' ? 'tcp' : profile.transport.type,
    };
    _addTransportParams(params, profile.transport);
    if (profile.flow.isNotEmpty) {
      params['flow'] = profile.flow;
    }
    if (profile.tls.realityEnabled) {
      params['security'] = 'reality';
      if (profile.tls.serverName.isNotEmpty) {
        params['sni'] = profile.tls.serverName;
      }
      params['fp'] = profile.tls.fingerprint.isEmpty
          ? 'chrome'
          : profile.tls.fingerprint;
      if (profile.tls.realityPublicKey.isNotEmpty) {
        params['pbk'] = profile.tls.realityPublicKey;
      }
      if (profile.tls.realityShortId.isNotEmpty) {
        params['sid'] = profile.tls.realityShortId;
      }
    } else if (profile.tls.enabled) {
      params['security'] = 'tls';
      _addTlsParams(params, profile.tls);
    } else {
      params['security'] = 'none';
    }
    return 'vless://${Uri.encodeComponent(profile.uuid)}@'
        '${_formatHost(profile.server)}:${profile.port}'
        '${_encodeQuery(params)}#${Uri.encodeComponent(profile.displayName)}';
  }

  String _serializeVmess(ProxyProfile profile) {
    final map = <String, String>{
      'v': '2',
      'ps': profile.displayName,
      'add': profile.server,
      'port': '${profile.port}',
      'id': profile.uuid,
      'aid': '${profile.alterId}',
      'scy': profile.security.isEmpty ? 'auto' : profile.security,
      'net': profile.transport.type == 'none' ? 'tcp' : profile.transport.type,
      'type': 'none',
      'host': profile.transport.host,
      'path': profile.transport.path,
      if (profile.transport.serviceName.isNotEmpty)
        'serviceName': profile.transport.serviceName,
      'tls': profile.tls.enabled ? 'tls' : '',
      if (profile.tls.serverName.isNotEmpty) 'sni': profile.tls.serverName,
      if (profile.tls.alpn.isNotEmpty) 'alpn': profile.tls.alpn.join(','),
      if (profile.tls.fingerprint.isNotEmpty) 'fp': profile.tls.fingerprint,
      if (profile.tls.insecure) 'allowInsecure': '1',
    };
    final encoded = base64Encode(utf8.encode(jsonEncode(map)));
    return 'vmess://$encoded';
  }

  String _serializeShadowsocks(ProxyProfile profile) {
    final userInfo = _encodeBase64Url('${profile.method}:${profile.password}');
    final params = <String, String>{};
    if (profile.plugin.isNotEmpty) {
      params['plugin'] = profile.pluginOpts.isEmpty
          ? profile.plugin
          : '${profile.plugin};${profile.pluginOpts}';
    }
    return 'ss://$userInfo@${_formatHost(profile.server)}:${profile.port}'
        '${_encodeQuery(params)}#${Uri.encodeComponent(profile.displayName)}';
  }

  String _serializeTrojan(ProxyProfile profile) {
    final params = <String, String>{
      'type': profile.transport.type == 'none' ? 'tcp' : profile.transport.type,
      'security': profile.tls.enabled ? 'tls' : 'none',
    };
    _addTransportParams(params, profile.transport);
    if (profile.tls.enabled) {
      _addTlsParams(params, profile.tls);
    }
    return 'trojan://${Uri.encodeComponent(profile.password)}@'
        '${_formatHost(profile.server)}:${profile.port}'
        '${_encodeQuery(params)}#${Uri.encodeComponent(profile.displayName)}';
  }

  String _serializeHysteria2(ProxyProfile profile) {
    final params = <String, String>{};
    _addTlsParams(params, profile.tls);
    if (profile.obfs.isNotEmpty) {
      params['obfs'] = profile.obfs;
      if (profile.obfsPassword.isNotEmpty) {
        params['obfs-password'] = profile.obfsPassword;
      }
    }
    return 'hysteria2://${Uri.encodeComponent(profile.password)}@'
        '${_formatHost(profile.server)}:${profile.port}'
        '${_encodeQuery(params)}#${Uri.encodeComponent(profile.displayName)}';
  }

  String _serializeTuic(ProxyProfile profile) {
    final params = <String, String>{
      'congestion_control': profile.congestionControl,
      'udp_relay_mode': profile.udpRelayMode,
    };
    if (profile.zeroRttHandshake) {
      params['zero_rtt_handshake'] = '1';
    }
    if (profile.tls.serverName.isNotEmpty) {
      params['sni'] = profile.tls.serverName;
    }
    if (profile.tls.alpn.isNotEmpty) {
      params['alpn'] = profile.tls.alpn.join(',');
    }
    if (profile.tls.fingerprint.isNotEmpty) {
      params['fp'] = profile.tls.fingerprint;
    }
    if (profile.tls.insecure) {
      params['allow_insecure'] = '1';
    }
    if (profile.tls.disableSni) {
      params['disable_sni'] = '1';
    }
    final userInfo =
        '${Uri.encodeComponent(profile.uuid)}:${Uri.encodeComponent(profile.password)}';
    return 'tuic://$userInfo@${_formatHost(profile.server)}:${profile.port}'
        '${_encodeQuery(params)}#${Uri.encodeComponent(profile.displayName)}';
  }

  String _serializeSsr(ProxyProfile profile) {
    final query = <String, String>{
      if (profile.ssrObfsParam.isNotEmpty)
        'obfsparam': _encodeBase64Url(profile.ssrObfsParam),
      if (profile.ssrProtocolParam.isNotEmpty)
        'protoparam': _encodeBase64Url(profile.ssrProtocolParam),
      'remarks': _encodeBase64Url(profile.displayName),
    };
    final main =
        '${_formatHost(profile.server)}:${profile.port}:'
        '${profile.ssrProtocol}:${profile.method}:${profile.ssrObfs}:'
        '${_encodeBase64Url(profile.password)}/'
        '${_encodeQuery(query)}';
    return 'ssr://${_encodeBase64Url(main)}';
  }

  String _serializeHysteria1(ProxyProfile profile) {
    final params = <String, String>{
      'protocol': profile.hysteriaProtocol,
      'auth': profile.password,
      'upmbps': '${profile.upMbps}',
      'downmbps': '${profile.downMbps}',
    };
    if (profile.hysteriaObfs.isNotEmpty) {
      params['obfs'] = profile.hysteriaObfs;
    }
    if (profile.hysteriaPorts.isNotEmpty) {
      params['mport'] = profile.hysteriaPorts;
    }
    _addTlsParams(params, profile.tls);
    return 'hysteria://${_formatHost(profile.server)}:${profile.port}'
        '${_encodeQuery(params)}#${Uri.encodeComponent(profile.displayName)}';
  }

  void _addTransportParams(
    Map<String, String> params,
    ProfileTransport transport,
  ) {
    switch (transport.type) {
      case 'ws':
      case 'http':
      case 'httpupgrade':
        if (transport.path.isNotEmpty) params['path'] = transport.path;
        if (transport.host.isNotEmpty) params['host'] = transport.host;
      case 'grpc':
        if (transport.serviceName.isNotEmpty) {
          params['serviceName'] = transport.serviceName;
        }
    }
  }

  void _addTlsParams(Map<String, String> params, ProfileTls tls) {
    if (tls.serverName.isNotEmpty) params['sni'] = tls.serverName;
    if (tls.alpn.isNotEmpty) params['alpn'] = tls.alpn.join(',');
    if (tls.fingerprint.isNotEmpty) params['fp'] = tls.fingerprint;
    if (tls.insecure) params['allowInsecure'] = '1';
  }

  static String _formatHost(String host) {
    final trimmed = host.trim();
    if (trimmed.contains(':') && !trimmed.startsWith('[')) {
      return '[$trimmed]';
    }
    return trimmed;
  }

  static String _encodeBase64Url(String text) {
    return base64UrlEncode(utf8.encode(text)).replaceAll('=', '');
  }

  static String _encodeQuery(Map<String, String> params) {
    if (params.isEmpty) return '';
    final pairs = params.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    return '?$pairs';
  }
}
