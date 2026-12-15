import 'package:yaml/yaml.dart';

import '../models/import_result.dart';
import '../models/proxy_profile.dart';
import 'base64_support.dart';
import 'share_link_parser.dart';

/// Imports `proxies` from a Clash/Mihomo configuration or subscription.
class ClashYamlParser {
  const ClashYamlParser();

  ShareLinkImportResult parseText(String input) {
    final result = ShareLinkImportResult();
    final dynamic document;
    try {
      document = loadYaml(input);
    } catch (e) {
      result.issues.add(ImportIssue('Clash YAML 解析失败：$e'));
      return result;
    }
    final plain = _toPlain(document);
    if (plain is! Map) {
      result.issues.add(const ImportIssue('不是有效的 Clash YAML 配置'));
      return result;
    }
    final proxyList = plain['proxies'];
    if (proxyList is! List) {
      final hasProviders = plain['proxy-providers'] != null;
      result.issues.add(
        ImportIssue(
          hasProviders
              ? '此 Clash 配置只包含 proxy-providers，未展开远程引用'
              : 'Clash 配置中没有 proxies 列表',
        ),
      );
      return result;
    }
    for (var i = 0; i < proxyList.length; i++) {
      final raw = proxyList[i];
      if (raw is! Map) {
        result.issues.add(ImportIssue('第 ${i + 1} 个代理不是对象'));
        continue;
      }
      try {
        final profile = _parseProxy(raw);
        profile.refreshSourceKey();
        result.profiles.add(profile);
      } catch (e) {
        result.issues.add(
          ImportIssue(
            '第 ${i + 1} 个代理：${e.toString().replaceFirst('FormatException: ', '')}',
          ),
        );
      }
    }
    if (result.profiles.isEmpty && result.issues.isEmpty) {
      result.issues.add(const ImportIssue('Clash YAML 中没有可用代理'));
    }
    return result;
  }

  ProxyProfile _parseProxy(Map raw) {
    final map = raw.cast<String, dynamic>();
    final type = _str(map, 'type').toLowerCase();
    final name = _str(map, 'name');
    final server = _str(map, 'server');
    final port = _int(map, 'port');
    if (server.isEmpty || port == null || port < 1 || port > 65535) {
      throw const FormatException('地址或端口无效');
    }
    switch (type) {
      case 'ss':
        return _parseShadowsocks(map, name, server, port);
      case 'ssr':
        return _parseSsr(map, name, server, port);
      case 'vmess':
        return _parseVmess(map, name, server, port);
      case 'vless':
        return _parseVless(map, name, server, port);
      case 'trojan':
        return _parseTrojan(map, name, server, port);
      case 'hysteria':
        return _parseHysteria1(map, name, server, port);
      case 'hysteria2':
      case 'hy2':
        return _parseHysteria2(map, name, server, port);
      case 'tuic':
        return _parseTuic(map, name, server, port);
      default:
        throw FormatException('不支持的 Clash 代理类型：$type');
    }
  }

  ProxyProfile _parseShadowsocks(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    final method = _str(map, 'cipher');
    final password = _str(map, 'password');
    if (method.isEmpty || password.isEmpty) {
      throw const FormatException('Shadowsocks 缺少 cipher 或 password');
    }
    var plugin = '';
    var pluginOpts = '';
    final pluginName = _str(map, 'plugin').toLowerCase();
    final opts = _map(map['plugin-opts']);
    if (pluginName == 'obfs' || pluginName == 'obfs-local') {
      final mode = _str(opts, 'mode', 'http');
      final host = _str(opts, 'host');
      plugin = 'obfs-local';
      pluginOpts = 'obfs=$mode${host.isEmpty ? '' : ';obfs-host=$host'}';
    } else if (pluginName == 'v2ray-plugin') {
      final mode = _str(opts, 'mode', 'websocket');
      final host = _str(opts, 'host');
      final path = _str(opts, 'path');
      final tls = _bool(opts['tls']);
      plugin = 'v2ray-plugin';
      pluginOpts = [
        'mode=$mode',
        if (host.isNotEmpty) 'host=$host',
        if (path.isNotEmpty) 'path=$path',
        if (tls) 'tls',
      ].join(';');
    } else if (pluginName.isNotEmpty) {
      throw FormatException('不支持的 Shadowsocks 插件：$pluginName');
    }
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.shadowsocks,
      server: server,
      port: port,
      method: method,
      password: password,
      plugin: plugin,
      pluginOpts: pluginOpts,
    );
  }

  ProxyProfile _parseSsr(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    final method = _str(map, 'cipher');
    final password = _str(map, 'password');
    if (method.isEmpty || password.isEmpty) {
      throw const FormatException('SSR 缺少 cipher 或 password');
    }
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.ssr,
      server: server,
      port: port,
      method: method,
      password: password,
      ssrProtocol: _str(map, 'protocol', 'origin'),
      ssrProtocolParam: _str(map, 'protocol-param'),
      ssrObfs: _str(map, 'obfs', 'plain'),
      ssrObfsParam: _str(map, 'obfs-param'),
    );
  }

  ProxyProfile _parseVmess(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    final uuid = _str(map, 'uuid');
    if (uuid.isEmpty) throw const FormatException('VMess 缺少 uuid');
    final transport = _transport(map, defaultHttpAsH2: false);
    final tls = _tls(map, enabled: _bool(map['tls']), server: server);
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.vmess,
      server: server,
      port: port,
      uuid: uuid,
      alterId: _int(map, 'alterId') ?? 0,
      security: _normalizeVmessSecurity(_str(map, 'cipher', 'auto')),
      transport: transport,
      tls: tls,
    );
  }

  ProxyProfile _parseVless(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    final uuid = _str(map, 'uuid');
    if (uuid.isEmpty) throw const FormatException('VLESS 缺少 uuid');
    final transport = _transport(map, defaultHttpAsH2: true);
    final reality = _map(map['reality-opts']);
    final realityEnabled = reality.isNotEmpty;
    final tls = _tls(
      map,
      enabled: _bool(map['tls']) || realityEnabled,
      server: server,
      realityEnabled: realityEnabled,
      realityPublicKey: _str(reality, 'public-key'),
      realityShortId: _str(reality, 'short-id'),
    );
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.vless,
      server: server,
      port: port,
      uuid: uuid,
      flow: _str(map, 'flow'),
      transport: transport,
      tls: tls,
    );
  }

  ProxyProfile _parseTrojan(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    final password = _str(map, 'password');
    if (password.isEmpty) throw const FormatException('Trojan 缺少 password');
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.trojan,
      server: server,
      port: port,
      password: password,
      transport: _transport(map, defaultHttpAsH2: false),
      tls: _tls(map, enabled: true, server: server),
    );
  }

  ProxyProfile _parseHysteria1(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    var auth = _str(map, 'auth-str');
    if (auth.isEmpty) {
      final encoded = _str(map, 'auth');
      if (encoded.isNotEmpty) {
        auth = tryDecodeBase64Text(encoded) ?? encoded;
      }
    }
    if (auth.isEmpty) {
      throw const FormatException('Hysteria v1 缺少 auth-str/auth');
    }
    final protocol = _str(map, 'protocol', 'udp').toLowerCase();
    if (!const {'udp', 'wechat-video', 'faketcp'}.contains(protocol)) {
      throw FormatException('不支持的 Hysteria v1 protocol：$protocol');
    }
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.hysteria1,
      server: server,
      port: port,
      password: auth,
      upMbps: _parseMbps(map['up'], 10),
      downMbps: _parseMbps(map['down'], 100),
      hysteriaProtocol: protocol,
      hysteriaObfs: _str(map, 'obfs'),
      hysteriaPorts: _str(map, 'ports'),
      tls: _tls(map, enabled: true, server: server),
    );
  }

  ProxyProfile _parseHysteria2(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    final password = _str(map, 'password');
    if (password.isEmpty) throw const FormatException('Hysteria2 缺少 password');
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.hysteria2,
      server: server,
      port: port,
      password: password,
      obfs: _str(map, 'obfs'),
      obfsPassword: _firstNonEmpty([
        _str(map, 'obfs-password'),
        _str(map, 'obfs_password'),
      ]),
      tls: _tls(map, enabled: true, server: server),
    );
  }

  ProxyProfile _parseTuic(
    Map<String, dynamic> map,
    String name,
    String server,
    int port,
  ) {
    final uuid = _str(map, 'uuid');
    final password = _str(map, 'password');
    if (uuid.isEmpty || password.isEmpty) {
      throw const FormatException('TUIC 缺少 uuid 或 password');
    }
    return ProxyProfile(
      name: name.isEmpty ? '$server:$port' : name,
      protocol: ProxyProtocol.tuic,
      server: server,
      port: port,
      uuid: uuid,
      password: password,
      congestionControl: _firstNonEmpty([
        _str(map, 'congestion-controller'),
        _str(map, 'congestion_control'),
      ], 'bbr'),
      udpRelayMode: _firstNonEmpty([
        _str(map, 'udp-relay-mode'),
        _str(map, 'udp_relay_mode'),
      ], 'native'),
      zeroRttHandshake: _bool(map['reduce-rtt']),
      tls: _tls(map, enabled: true, server: server),
    );
  }

  ProfileTls _tls(
    Map<String, dynamic> map, {
    required bool enabled,
    required String server,
    bool realityEnabled = false,
    String realityPublicKey = '',
    String realityShortId = '',
  }) {
    return ProfileTls(
      enabled: enabled,
      serverName: _firstNonEmpty([
        _str(map, 'servername'),
        _str(map, 'sni'),
        server,
      ]),
      insecure: _bool(map['skip-cert-verify']),
      alpn: _stringList(map['alpn']),
      fingerprint: _firstNonEmpty([
        _str(map, 'client-fingerprint'),
        _str(map, 'fingerprint'),
      ]),
      disableSni: _bool(map['disable-sni']),
      realityEnabled: realityEnabled,
      realityPublicKey: realityPublicKey,
      realityShortId: realityShortId,
    );
  }

  ProfileTransport _transport(
    Map<String, dynamic> map, {
    required bool defaultHttpAsH2,
  }) {
    final network = _str(map, 'network', 'tcp').toLowerCase();
    switch (network) {
      case '':
      case 'tcp':
        return ProfileTransport();
      case 'ws':
        final ws = _map(map['ws-opts']);
        final headers = _map(ws['headers']);
        final host = _firstNonEmpty([
          _str(headers, 'Host'),
          _str(headers, 'host'),
          _str(ws, 'host'),
        ]);
        return ProfileTransport(
          type: _bool(ws['v2ray-http-upgrade']) ? 'httpupgrade' : 'ws',
          path: _firstNonEmpty([_str(ws, 'path')], '/'),
          host: host,
        );
      case 'grpc':
        final grpc = _map(map['grpc-opts']);
        return ProfileTransport(
          type: 'grpc',
          serviceName: _str(grpc, 'grpc-service-name'),
        );
      case 'h2':
      case 'http':
        final opts = _map(network == 'h2' ? map['h2-opts'] : map['http-opts']);
        final host = opts['host'];
        return ProfileTransport(
          type: 'http',
          path: _firstNonEmpty([_str(opts, 'path')], '/'),
          host: host is List && host.isNotEmpty
              ? host.first.toString()
              : _str(opts, 'host'),
        );
      case 'httpupgrade':
        final ws = _map(map['ws-opts']);
        final headers = _map(ws['headers']);
        return ProfileTransport(
          type: 'httpupgrade',
          path: _firstNonEmpty([_str(ws, 'path')], '/'),
          host: _firstNonEmpty([_str(headers, 'Host'), _str(headers, 'host')]),
        );
      default:
        throw FormatException('不支持的传输网络：$network');
    }
  }

  static String _normalizeVmessSecurity(String value) {
    final v = value.toLowerCase();
    return switch (v) {
      '' || 'auto' => 'auto',
      'none' => 'none',
      'zero' => 'zero',
      'aes-128-cfb' => 'aes-128-cfb',
      'aes-128-gcm' => 'aes-128-gcm',
      'chacha20-poly1305' || 'chacha20-ietf-poly1305' => 'chacha20-poly1305',
      _ => 'auto',
    };
  }

  static int _parseMbps(dynamic raw, int fallback) {
    if (raw == null) return fallback;
    final match = RegExp(r'\d+').firstMatch(raw.toString());
    if (match == null) return fallback;
    final value = int.tryParse(match.group(0)!);
    return value == null || value <= 0 ? fallback : value;
  }

  static dynamic _toPlain(dynamic value) {
    if (value is YamlMap) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): _toPlain(entry.value),
      };
    }
    if (value is YamlList) {
      return value.map(_toPlain).toList();
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): _toPlain(entry.value),
      };
    }
    if (value is List) return value.map(_toPlain).toList();
    return value;
  }

  static String _str(Map map, String key, [String fallback = '']) {
    final value = map[key];
    return value == null ? fallback : value.toString().trim();
  }

  static String _firstNonEmpty(List<String> values, [String fallback = '']) {
    for (final value in values) {
      if (value.trim().isNotEmpty) return value.trim();
    }
    return fallback;
  }

  static int? _int(Map map, String key) {
    final value = map[key];
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  static bool _bool(dynamic value) {
    if (value is bool) return value;
    final text = value?.toString().toLowerCase().trim() ?? '';
    return text == 'true' || text == '1' || text == 'yes' || text == 'on';
  }

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map) return value.cast<String, dynamic>();
    return <String, dynamic>{};
  }

  static List<String> _stringList(dynamic value) {
    if (value is List) {
      return value
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    if (value is String) {
      return value
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return [];
  }
}

/// Chooses the parser for a subscription body or import text.
class SubscriptionContentParser {
  const SubscriptionContentParser();

  ShareLinkImportResult parseText(String input) {
    final trimmed = input.trim();
    if (_looksLikeClashYaml(trimmed)) {
      return const ClashYamlParser().parseText(trimmed);
    }
    final decoded = tryDecodeBase64Text(trimmed);
    if (decoded != null && _looksLikeClashYaml(decoded.trim())) {
      return const ClashYamlParser().parseText(decoded);
    }
    return const ShareLinkParser().parseText(trimmed);
  }

  static final RegExp _yamlKey = RegExp(
    r'^\s*(proxies|proxy-groups|proxy-providers|mixed-port|port|socks-port|mode)\s*:',
    multiLine: true,
  );

  static bool _looksLikeClashYaml(String text) {
    if (text.isEmpty) return false;
    return _yamlKey.hasMatch(text);
  }
}
