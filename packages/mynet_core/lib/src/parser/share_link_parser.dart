import 'dart:convert';

import '../models/import_result.dart';
import '../models/proxy_profile.dart';
import 'base64_support.dart';

class _SingleParse {
  final ProxyProfile? profile;
  final String? error;

  const _SingleParse.profile(this.profile) : error = null;
  const _SingleParse.error(this.error) : profile = null;
}

class _TransportParse {
  final ProfileTransport? transport;
  final String? error;

  const _TransportParse.ok(this.transport) : error = null;
  const _TransportParse.error(this.error) : transport = null;
}

/// Parses vmess/vless/shadowsocks/trojan/hysteria2/tuic share links.
///
/// SSR and Hysteria v1 are intentionally unsupported by the first release.
class ShareLinkParser {
  const ShareLinkParser();

  ShareLinkImportResult parseText(String input) {
    final result = ShareLinkImportResult();
    var text = input.trim();
    if (text.isEmpty) {
      result.issues.add(const ImportIssue('内容为空'));
      return result;
    }
    if (!text.contains('://')) {
      final decoded = tryDecodeBase64Text(text);
      if (decoded != null && decoded.contains('://')) {
        text = decoded;
      }
    }
    final lines = text.split(RegExp(r'\r?\n'));
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parsed = _parseLine(line);
      if (parsed.profile != null) {
        parsed.profile!.refreshSourceKey();
        result.profiles.add(parsed.profile!);
      } else if (parsed.error != null) {
        result.issues.add(
          ImportIssue(parsed.error!, line: i + 1, input: _shorten(line)),
        );
      }
    }
    if (result.profiles.isEmpty && result.issues.isEmpty) {
      result.issues.add(const ImportIssue('未找到分享链接'));
    }
    return result;
  }

  _SingleParse _parseLine(String line) {
    final schemeEnd = line.indexOf('://');
    if (schemeEnd <= 0) {
      return const _SingleParse.error('无法识别的链接');
    }
    final scheme = line.substring(0, schemeEnd).toLowerCase();
    try {
      switch (scheme) {
        case 'vmess':
          return _parseVmess(line);
        case 'vless':
          return _parseVless(line);
        case 'ss':
          return _parseShadowsocks(line);
        case 'trojan':
          return _parseTrojan(line);
        case 'ssr':
          return _parseSsr(line);
        case 'hysteria':
        case 'hy':
          return _parseHysteria1(line);
        case 'hysteria2':
        case 'hy2':
          return _parseHysteria2(line);
        case 'tuic':
          return _parseTuic(line);
        default:
          return _SingleParse.error('不支持的协议：$scheme');
      }
    } catch (e) {
      return _SingleParse.error('解析失败：$e');
    }
  }

  _SingleParse _parseVmess(String link) {
    final body = link.substring('vmess://'.length).split('#').first.trim();
    final decoded = tryDecodeBase64Text(body);
    if (decoded == null) {
      return const _SingleParse.error('VMess 链接 Base64 解码失败');
    }
    final dynamic raw;
    try {
      raw = jsonDecode(decoded);
    } catch (_) {
      return const _SingleParse.error('VMess 链接 JSON 无法解析');
    }
    if (raw is! Map) {
      return const _SingleParse.error('VMess 链接内容不是对象');
    }
    final map = raw.cast<String, dynamic>();
    String str(String key) {
      final value = map[key];
      return value == null ? '' : value.toString();
    }

    final server = _normalizeHost(str('add'));
    final port = int.tryParse(str('port'));
    final uuid = str('id');
    if (server.isEmpty || port == null || port < 1 || port > 65535) {
      return const _SingleParse.error('VMess 地址或端口无效');
    }
    if (uuid.isEmpty) {
      return const _SingleParse.error('VMess 缺少 UUID');
    }
    final network = str('net');
    final headerType = str('type');
    final transport = _buildTransport(
      network: network,
      path: str('path'),
      host: str('host'),
      headerType: headerType,
      serviceName: str('serviceName'),
    );
    if (transport.error != null) {
      return _SingleParse.error(transport.error!);
    }
    final tlsEnabled =
        str('tls').toLowerCase() == 'tls' ||
        str('tls').toLowerCase() == 'reality';
    final host = str('host');
    final tls = ProfileTls(
      enabled: tlsEnabled,
      serverName: _firstNonEmpty([str('sni'), host, server]),
      insecure:
          _toBool(str('allowInsecure')) || _toBool(str('skip-cert-verify')),
      alpn: _splitList(str('alpn')),
      fingerprint: str('fp'),
    );
    final securityRaw = _firstNonEmpty([str('scy'), str('security'), 'auto']);
    final security = _normalizeVmessSecurity(securityRaw);
    final name = _firstNonEmpty([str('ps'), '$server:$port']);
    final profile = ProxyProfile(
      name: name,
      protocol: ProxyProtocol.vmess,
      server: server,
      port: port,
      uuid: uuid,
      alterId: int.tryParse(str('aid')) ?? 0,
      security: security,
      transport: transport.transport,
      tls: tls,
    );
    return _SingleParse.profile(profile);
  }

  _SingleParse _parseVless(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null) return const _SingleParse.error('VLESS 链接无法解析');
    final server = _normalizeHost(uri.host);
    final port = uri.hasPort ? uri.port : 443;
    final uuid = _decode(uri.userInfo);
    if (server.isEmpty || port < 1 || port > 65535) {
      return const _SingleParse.error('VLESS 地址或端口无效');
    }
    if (uuid.isEmpty) {
      return const _SingleParse.error('VLESS 缺少 UUID');
    }
    final q = uri.queryParameters;
    final encryption = (q['encryption'] ?? 'none').toLowerCase();
    if (encryption.isNotEmpty && encryption != 'none') {
      return _SingleParse.error('不支持的 VLESS 加密方式：$encryption');
    }
    final security = (q['security'] ?? '').toLowerCase();
    final transport = _buildTransport(
      network: q['type'] ?? 'tcp',
      path: q['path'] ?? '',
      host: q['host'] ?? '',
      headerType: q['headerType'] ?? '',
      serviceName: q['serviceName'] ?? '',
    );
    if (transport.error != null) {
      return _SingleParse.error(transport.error!);
    }
    final reality = security == 'reality';
    final tlsEnabled = security == 'tls' || security == 'xtls' || reality;
    final tls = _buildTls(
      enabled: tlsEnabled,
      serverName: _firstNonEmpty([q['sni'], q['peer'], server]),
      insecure: _queryBool(q, ['allowInsecure', 'insecure']),
      alpn: _splitList(q['alpn'] ?? ''),
      fingerprint: _firstNonEmpty([q['fp'], reality ? 'chrome' : '']),
      disableSni: false,
      realityEnabled: reality,
      realityPublicKey: q['pbk'] ?? '',
      realityShortId: q['sid'] ?? '',
    );
    if (reality && tls.realityPublicKey.isEmpty) {
      return const _SingleParse.error('VLESS Reality 缺少公钥');
    }
    return _SingleParse.profile(
      ProxyProfile(
        name: _nameFromFragment(uri) ?? '$server:$port',
        protocol: ProxyProtocol.vless,
        server: server,
        port: port,
        uuid: uuid,
        flow: q['flow'] ?? '',
        transport: transport.transport,
        tls: tls,
      ),
    );
  }

  _SingleParse _parseShadowsocks(String link) {
    var body = link.substring('ss://'.length);
    String? name;
    final hash = body.indexOf('#');
    if (hash >= 0) {
      name = _decode(body.substring(hash + 1));
      body = body.substring(0, hash);
    }
    var plugin = '';
    var pluginOpts = '';
    final question = body.indexOf('?');
    if (question >= 0) {
      final query = Uri.splitQueryString(body.substring(question + 1));
      final pluginRaw = query['plugin'] ?? '';
      if (pluginRaw.isNotEmpty) {
        final semicolon = pluginRaw.indexOf(';');
        final rawName =
            (semicolon < 0 ? pluginRaw : pluginRaw.substring(0, semicolon))
                .trim()
                .toLowerCase();
        plugin = switch (rawName) {
          'obfs-local' || 'simple-obfs' || 'obfs' => 'obfs-local',
          'v2ray-plugin' => 'v2ray-plugin',
          _ => rawName,
        };
        if (plugin != 'obfs-local' && plugin != 'v2ray-plugin') {
          return _SingleParse.error('不支持的 Shadowsocks 插件：$rawName');
        }
        pluginOpts = semicolon < 0
            ? ''
            : pluginRaw.substring(semicolon + 1).trim();
      }
      body = body.substring(0, question);
    }

    String? userInfo;
    String? hostPort;
    final at = body.lastIndexOf('@');
    if (at >= 0) {
      userInfo = body.substring(0, at);
      hostPort = body.substring(at + 1);
    } else {
      final decoded = tryDecodeBase64Text(body);
      if (decoded == null) {
        return const _SingleParse.error('Shadowsocks 链接解码失败');
      }
      final decodedAt = decoded.lastIndexOf('@');
      if (decodedAt < 0) {
        return const _SingleParse.error('Shadowsocks 链接缺少服务器地址');
      }
      userInfo = decoded.substring(0, decodedAt);
      hostPort = decoded.substring(decodedAt + 1);
    }
    final credentials = _decodeUserInfo(userInfo);
    if (credentials == null) {
      return const _SingleParse.error('Shadowsocks 凭据无效');
    }
    final colon = credentials.indexOf(':');
    if (colon <= 0) {
      return const _SingleParse.error('Shadowsocks 缺少加密方式或密码');
    }
    final method = _normalizeShadowsocksMethod(
      credentials.substring(0, colon).trim(),
    );
    final password = credentials.substring(colon + 1);
    if (method.isEmpty || password.isEmpty) {
      return const _SingleParse.error('Shadowsocks 缺少加密方式或密码');
    }
    final hp = _parseHostPort(hostPort);
    if (hp == null) {
      return const _SingleParse.error('Shadowsocks 地址或端口无效');
    }
    final server = _normalizeHost(hp.$1);
    final port = hp.$2;
    if (server.isEmpty) {
      return const _SingleParse.error('Shadowsocks 缺少服务器地址');
    }
    return _SingleParse.profile(
      ProxyProfile(
        name: _firstNonEmpty([name ?? '', '$server:$port']),
        protocol: ProxyProtocol.shadowsocks,
        server: server,
        port: port,
        method: method,
        password: password,
        plugin: plugin,
        pluginOpts: pluginOpts,
      ),
    );
  }

  _SingleParse _parseSsr(String link) {
    final body = link.substring('ssr://'.length).split('#').first.trim();
    final decoded = tryDecodeBase64Text(body);
    if (decoded == null) {
      return const _SingleParse.error('SSR 链接 Base64 解码失败');
    }
    final question = decoded.indexOf('?');
    var mainPart = question >= 0 ? decoded.substring(0, question) : decoded;
    if (mainPart.endsWith('/')) {
      mainPart = mainPart.substring(0, mainPart.length - 1);
    }
    final query = question >= 0
        ? Uri.splitQueryString(decoded.substring(question + 1))
        : const <String, String>{};
    final parts = mainPart.split(':');
    if (parts.length < 6) {
      return const _SingleParse.error('SSR 链接字段数量不足');
    }
    final port = int.tryParse(parts[parts.length - 5]);
    final server = _normalizeHost(parts.sublist(0, parts.length - 5).join(':'));
    final protocol = parts[parts.length - 4].trim();
    final method = parts[parts.length - 3].trim();
    final obfs = parts[parts.length - 2].trim();
    final password = tryDecodeBase64Text(parts.last) ?? '';
    if (server.isEmpty || port == null || port < 1 || port > 65535) {
      return const _SingleParse.error('SSR 地址或端口无效');
    }
    if (method.isEmpty || password.isEmpty) {
      return const _SingleParse.error('SSR 缺少加密方式或密码');
    }
    if (protocol.isEmpty || obfs.isEmpty) {
      return const _SingleParse.error('SSR 缺少协议或混淆参数');
    }
    final name = tryDecodeBase64Text(query['remarks'] ?? '') ?? '';
    final obfsParam = tryDecodeBase64Text(query['obfsparam'] ?? '') ?? '';
    final protocolParam = tryDecodeBase64Text(query['protoparam'] ?? '') ?? '';
    return _SingleParse.profile(
      ProxyProfile(
        name: _firstNonEmpty([name, '$server:$port']),
        protocol: ProxyProtocol.ssr,
        server: server,
        port: port,
        method: method,
        password: password,
        ssrProtocol: protocol,
        ssrProtocolParam: protocolParam,
        ssrObfs: obfs,
        ssrObfsParam: obfsParam,
      ),
    );
  }

  _SingleParse _parseHysteria1(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null) return const _SingleParse.error('Hysteria v1 链接无法解析');
    final server = _normalizeHost(uri.host);
    final port = uri.hasPort ? uri.port : 443;
    if (server.isEmpty || port < 1 || port > 65535) {
      return const _SingleParse.error('Hysteria v1 地址或端口无效');
    }
    final q = uri.queryParameters;
    final auth = _firstNonEmpty([q['auth'], _decode(uri.userInfo)]);
    if (auth.isEmpty) {
      return const _SingleParse.error('Hysteria v1 缺少认证信息');
    }
    final up = _parseMbps(q['upmbps'] ?? q['up'], 10);
    final down = _parseMbps(q['downmbps'] ?? q['down'], 100);
    final protocol = (q['protocol'] ?? 'udp').toLowerCase();
    if (!const {'udp', 'wechat-video', 'faketcp'}.contains(protocol)) {
      return _SingleParse.error('不支持的 Hysteria v1 协议：$protocol');
    }
    var obfs = q['obfs'] ?? '';
    final obfsParam = _firstNonEmpty([
      q['obfsParam'],
      q['obfs-param'],
      q['obfs_param'],
    ]);
    if (obfs == 'xplus' && obfsParam.isNotEmpty) {
      obfs = obfsParam;
    }
    final tls = _buildTls(
      enabled: true,
      serverName: _firstNonEmpty([q['peer'], q['sni'], server]),
      insecure: _queryBool(q, ['insecure', 'allowInsecure']),
      alpn: _splitList(q['alpn'] ?? ''),
      fingerprint: q['fingerprint'] ?? q['fp'] ?? '',
    );
    return _SingleParse.profile(
      ProxyProfile(
        name: _nameFromFragment(uri) ?? '$server:$port',
        protocol: ProxyProtocol.hysteria1,
        server: server,
        port: port,
        password: auth,
        upMbps: up,
        downMbps: down,
        hysteriaProtocol: protocol,
        hysteriaObfs: obfs,
        hysteriaObfsParam: '',
        hysteriaPorts: _firstNonEmpty([q['mport'], q['ports']]),
        tls: tls,
      ),
    );
  }

  static int _parseMbps(String? raw, int fallback) {
    if (raw == null) return fallback;
    final match = RegExp(r'\d+').firstMatch(raw);
    if (match == null) return fallback;
    final value = int.tryParse(match.group(0)!);
    return value == null || value <= 0 ? fallback : value;
  }

  _SingleParse _parseTrojan(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null) return const _SingleParse.error('Trojan 链接无法解析');
    final server = _normalizeHost(uri.host);
    final port = uri.hasPort ? uri.port : 443;
    final password = _decode(uri.userInfo);
    if (server.isEmpty || port < 1 || port > 65535) {
      return const _SingleParse.error('Trojan 地址或端口无效');
    }
    if (password.isEmpty) {
      return const _SingleParse.error('Trojan 缺少密码');
    }
    final q = uri.queryParameters;
    final transport = _buildTransport(
      network: q['type'] ?? 'tcp',
      path: q['path'] ?? '',
      host: q['host'] ?? '',
      headerType: q['headerType'] ?? '',
      serviceName: q['serviceName'] ?? '',
    );
    if (transport.error != null) {
      return _SingleParse.error(transport.error!);
    }
    final tls = _buildTls(
      enabled: (q['security'] ?? 'tls').toLowerCase() != 'none',
      serverName: _firstNonEmpty([q['sni'], q['peer'], server]),
      insecure: _queryBool(q, ['allowInsecure', 'insecure']),
      alpn: _splitList(q['alpn'] ?? ''),
      fingerprint: q['fp'] ?? '',
    );
    return _SingleParse.profile(
      ProxyProfile(
        name: _nameFromFragment(uri) ?? '$server:$port',
        protocol: ProxyProtocol.trojan,
        server: server,
        port: port,
        password: password,
        transport: transport.transport,
        tls: tls,
      ),
    );
  }

  _SingleParse _parseHysteria2(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null) return const _SingleParse.error('Hysteria2 链接无法解析');
    final server = _normalizeHost(uri.host);
    final port = uri.hasPort ? uri.port : 443;
    final password = _decode(uri.userInfo);
    if (server.isEmpty || port < 1 || port > 65535) {
      return const _SingleParse.error('Hysteria2 地址或端口无效');
    }
    final q = uri.queryParameters;
    final obfs = (q['obfs'] ?? '').toLowerCase();
    if (obfs.isNotEmpty && obfs != 'salamander' && obfs != 'gecko') {
      return _SingleParse.error('不支持的 Hysteria2 混淆方式：$obfs');
    }
    final tls = _buildTls(
      enabled: true,
      serverName: _firstNonEmpty([q['sni'], server]),
      insecure: _queryBool(q, ['insecure', 'allowInsecure']),
      alpn: _splitList(q['alpn'] ?? ''),
      fingerprint: q['fp'] ?? '',
    );
    return _SingleParse.profile(
      ProxyProfile(
        name: _nameFromFragment(uri) ?? '$server:$port',
        protocol: ProxyProtocol.hysteria2,
        server: server,
        port: port,
        password: password,
        obfs: obfs,
        obfsPassword: _firstNonEmpty([q['obfs-password'], q['obfsPassword']]),
        tls: tls,
      ),
    );
  }

  _SingleParse _parseTuic(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null) return const _SingleParse.error('TUIC 链接无法解析');
    final server = _normalizeHost(uri.host);
    final port = uri.hasPort ? uri.port : 443;
    final rawUser = _decode(uri.userInfo);
    final colon = rawUser.indexOf(':');
    if (server.isEmpty || port < 1 || port > 65535) {
      return const _SingleParse.error('TUIC 地址或端口无效');
    }
    if (colon <= 0 || colon == rawUser.length - 1) {
      return const _SingleParse.error('TUIC 缺少 UUID 或密码');
    }
    final uuid = rawUser.substring(0, colon);
    final password = rawUser.substring(colon + 1);
    final q = uri.queryParameters;
    final tls = _buildTls(
      enabled: true,
      serverName: _firstNonEmpty([q['sni'], server]),
      insecure: _queryBool(q, ['allow_insecure', 'allowInsecure', 'insecure']),
      alpn: q['alpn'] == null ? const ['h3'] : _splitList(q['alpn']!),
      fingerprint: q['fp'] ?? '',
      disableSni: _queryBool(q, ['disable_sni', 'disableSni']),
    );
    return _SingleParse.profile(
      ProxyProfile(
        name: _nameFromFragment(uri) ?? '$server:$port',
        protocol: ProxyProtocol.tuic,
        server: server,
        port: port,
        uuid: uuid,
        password: password,
        congestionControl: q['congestion_control'] ?? 'bbr',
        udpRelayMode: q['udp_relay_mode'] ?? 'native',
        zeroRttHandshake: _queryBool(q, ['zero_rtt_handshake']),
        tls: tls,
      ),
    );
  }

  ProfileTls _buildTls({
    required bool enabled,
    required String serverName,
    required bool insecure,
    required List<String> alpn,
    required String fingerprint,
    bool disableSni = false,
    bool realityEnabled = false,
    String realityPublicKey = '',
    String realityShortId = '',
  }) {
    return ProfileTls(
      enabled: enabled,
      serverName: serverName,
      insecure: insecure,
      alpn: alpn,
      fingerprint: fingerprint,
      disableSni: disableSni,
      realityEnabled: realityEnabled,
      realityPublicKey: realityPublicKey,
      realityShortId: realityShortId,
    );
  }

  _TransportParse _buildTransport({
    required String network,
    required String path,
    required String host,
    required String headerType,
    required String serviceName,
  }) {
    final n = network.trim().toLowerCase();
    if (n.isEmpty || n == 'tcp' || n == 'raw') {
      if (headerType.toLowerCase() == 'http') {
        return const _TransportParse.error('不支持 TCP HTTP 伪装传输');
      }
      return _TransportParse.ok(ProfileTransport());
    }
    if (n == 'ws' || n == 'websocket') {
      return _TransportParse.ok(
        ProfileTransport(
          type: 'ws',
          path: path.isEmpty ? '/' : path,
          host: host,
        ),
      );
    }
    if (n == 'grpc') {
      return _TransportParse.ok(
        ProfileTransport(
          type: 'grpc',
          serviceName: serviceName.isNotEmpty ? serviceName : path,
        ),
      );
    }
    if (n == 'http' || n == 'h2') {
      return _TransportParse.ok(
        ProfileTransport(
          type: 'http',
          path: path.isEmpty ? '/' : path,
          host: host,
        ),
      );
    }
    if (n == 'httpupgrade') {
      return _TransportParse.ok(
        ProfileTransport(
          type: 'httpupgrade',
          path: path.isEmpty ? '/' : path,
          host: host,
        ),
      );
    }
    return _TransportParse.error('不支持的传输方式：$network');
  }

  static String? _nameFromFragment(Uri uri) {
    if (uri.fragment.isEmpty) return null;
    final decoded = _decode(uri.fragment);
    return decoded.isEmpty ? null : decoded;
  }

  static String _decode(String? value) {
    if (value == null || value.isEmpty) return '';
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      return value;
    }
  }

  static String _normalizeHost(String host) {
    var h = host.trim();
    if (h.startsWith('[') && h.endsWith(']')) {
      h = h.substring(1, h.length - 1);
    }
    return h;
  }

  static String _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (value == null) continue;
      if (value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }

  static List<String> _splitList(String value) {
    return value
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  static bool _toBool(String value) {
    final v = value.trim().toLowerCase();
    return v == '1' || v == 'true' || v == 'yes' || v == 'on';
  }

  static bool _queryBool(Map<String, String> q, List<String> keys) {
    for (final key in keys) {
      final value = q[key];
      if (value != null && _toBool(value)) return true;
    }
    return false;
  }

  static String _normalizeVmessSecurity(String value) {
    final v = value.toLowerCase().trim();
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

  static String _normalizeShadowsocksMethod(String method) {
    return switch (method.toLowerCase()) {
      'chacha20-poly1305' => 'chacha20-ietf-poly1305',
      _ => method,
    };
  }

  static String? _decodeUserInfo(String input) {
    final decoded = _decode(input);
    if (decoded.contains(':')) return decoded;
    final fromBase64 = tryDecodeBase64Text(input);
    if (fromBase64 != null && fromBase64.contains(':')) return fromBase64;
    return decoded.isEmpty ? null : decoded;
  }

  static (String, int)? _parseHostPort(String value) {
    var host = '';
    var portText = '';
    final v = value.trim();
    if (v.startsWith('[')) {
      final end = v.indexOf(']');
      if (end < 0) return null;
      host = v.substring(1, end);
      final rest = v.substring(end + 1);
      if (!rest.startsWith(':')) return null;
      portText = rest.substring(1);
    } else {
      final colon = v.lastIndexOf(':');
      if (colon < 0) return null;
      host = v.substring(0, colon);
      portText = v.substring(colon + 1);
    }
    final port = int.tryParse(portText);
    if (port == null || port < 1 || port > 65535) return null;
    return (host, port);
  }

  static String _shorten(String input) {
    if (input.length <= 40) return input;
    return '${input.substring(0, 24)}…';
  }
}
