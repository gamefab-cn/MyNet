import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/app_settings.dart';
import '../models/dns_config.dart';
import '../models/proxy_profile.dart';
import '../models/routing.dart';
import '../models/rule_set.dart';

class ConfigCompileException implements Exception {
  final String message;

  const ConfigCompileException(this.message);

  @override
  String toString() => message;
}

class CompiledConfig {
  final Map<String, dynamic> config;
  final String json;
  final List<String> warnings;

  const CompiledConfig({
    required this.config,
    required this.json,
    required this.warnings,
  });
}

class LatencyProbeConfig {
  final CompiledConfig compiled;
  final Map<String, String> tagByProfileId;

  const LatencyProbeConfig({
    required this.compiled,
    required this.tagByProfileId,
  });
}

/// Compiles the normalized MyNet models into a sing-box JSON configuration.
class ConfigCompiler {
  const ConfigCompiler();

  /// Common LAN / corporate intranet domain suffixes that must resolve through
  /// the OS system DNS & hosts file rather than a public upstream DNS server.
  static const List<String> localDomainSuffixes = [
    'local',
    'lan',
    'home',
    'internal',
    'intranet',
    'corp',
    'localdomain',
    'home.arpa',
    'localhost',
  ];

  CompiledConfig compile({
    required AppSettings settings,
    required List<ProxyProfile> profiles,
    required RoutingConfig routing,
    required DnsConfig dns,
    required String apiSecret,
    int? upstreamPort,
    List<RuleSetEntry> ruleSets = const [],
    String? ruleSetsDirectory,
    List<String> tunExcludeAddresses = const [],
    bool androidVpn = false,
  }) {
    final warnings = <String>[];
    _validatePort(settings.mixedPort, '本地代理端口');
    _validatePort(settings.apiPort, '本地控制端口');
    if (apiSecret.trim().isEmpty) {
      throw const ConfigCompileException('本地控制 API 密钥不能为空');
    }

    final needsProxy = settings.routingMode != RoutingMode.direct;
    ProxyProfile? active;
    if (settings.activeProfileId != null) {
      for (final profile in profiles) {
        if (profile.id == settings.activeProfileId) {
          active = profile;
          break;
        }
      }
    }
    if (needsProxy) {
      if (active == null) {
        throw const ConfigCompileException('未选择当前节点');
      }
      if (!active.enabled) {
        throw const ConfigCompileException('当前节点已停用');
      }
    }
    final usesMihomo =
        needsProxy &&
        (active!.protocol == ProxyProtocol.ssr ||
            active.protocol == ProxyProtocol.hysteria1);
    if (usesMihomo) {
      if (androidVpn) {
        throw const ConfigCompileException(
          'Android 暂不支持 SSR / Hysteria v1 节点，请选择 sing-box 原生协议节点',
        );
      }
      if (upstreamPort == null || upstreamPort < 1 || upstreamPort > 65535) {
        throw const ConfigCompileException('SSR/Hysteria v1 节点需要有效的本地上游端口');
      }
    }

    final outbounds = <Map<String, dynamic>>[];
    if (needsProxy) {
      outbounds.add(
        usesMihomo
            ? {
                'type': 'socks',
                'tag': 'proxy',
                'server': '127.0.0.1',
                'server_port': upstreamPort,
                'version': '5',
              }
            : _outbound(active!),
      );
      if (active.tls.enabled && active.tls.insecure) {
        warnings.add('当前节点未校验证书（allowInsecure），存在中间人风险');
      }
    }
    outbounds.add({'type': 'direct', 'tag': 'direct'});
    final useLocalDns = !androidVpn;
    if (useLocalDns) {
      outbounds.add({
        'type': 'direct',
        'tag': 'direct-local',
        'domain_resolver': 'dns-local',
      });
    }
    final localDirectOutbound = useLocalDns ? 'direct-local' : 'direct';

    final routeRules = <Map<String, dynamic>>[
      {'action': 'sniff'},
    ];
    final isTun = androidVpn || settings.proxyMode == ProxyMode.tun;
    if (isTun) {
      routeRules.add({'protocol': 'dns', 'action': 'hijack-dns'});
    }
    var usesProcessRule = false;
    var resolvedForIpRules = false;
    var addedBuiltinLocalRule = false;
    final directDnsDomains = <String>{};
    final directDnsSuffixes = <String>{};
    final directDnsKeywords = <String>{};
    final referencedRuleSets = <String>{};
    final ruleSetByTag = {for (final entry in ruleSets) entry.tag: entry};
    if (settings.routingMode == RoutingMode.rule) {
      routeRules.add({'ip_is_private': true, 'outbound': 'direct'});
      for (final rule in routing.rules) {
        if (!rule.enabled) continue;
        final value = rule.value.trim();
        if (value.isEmpty) continue;
        if (rule.kind == RuleKind.processName && !isTun) {
          warnings.add('系统代理模式无法按进程分流，已忽略规则：$value');
          continue;
        }
        if (useLocalDns &&
            !addedBuiltinLocalRule &&
            rule.kind == RuleKind.ruleSet) {
          routeRules.add({
            'domain_suffix': localDomainSuffixes,
            'outbound': localDirectOutbound,
          });
          addedBuiltinLocalRule = true;
        }
        final match = <String, dynamic>{};
        var needsResolve = false;
        switch (rule.kind) {
          case RuleKind.domain:
            final normalized = _normalizeDomainValues(value);
            if (normalized.isEmpty) continue;
            match['domain'] = _singleOrList(normalized);
            if (rule.action == RouteAction.direct) {
              directDnsDomains.addAll(normalized);
            }
          case RuleKind.domainSuffix:
            final normalized = _normalizeDomainValues(value);
            if (normalized.isEmpty) continue;
            match['domain_suffix'] = _singleOrList(normalized);
            if (rule.action == RouteAction.direct) {
              directDnsSuffixes.addAll(normalized);
            }
          case RuleKind.domainKeyword:
            final normalized = _normalizeKeywordValues(value);
            if (normalized.isEmpty) continue;
            match['domain_keyword'] = _singleOrList(normalized);
            if (rule.action == RouteAction.direct) {
              directDnsKeywords.addAll(normalized);
            }
          case RuleKind.ipCidr:
            final normalized = _normalizeCidrValues(value);
            if (normalized.isEmpty) continue;
            match['ip_cidr'] = _singleOrList(normalized);
            needsResolve = true;
          case RuleKind.port:
            match['port'] = _parsePorts(value);
          case RuleKind.processName:
            final normalized = _splitStringValues(value);
            if (normalized.isEmpty) continue;
            match['process_name'] = _singleOrList(normalized);
            usesProcessRule = true;
          case RuleKind.ruleSet:
            final tags = _splitStringValues(value);
            if (tags.isEmpty) continue;
            match['rule_set'] = tags.length == 1 ? tags.first : tags;
            referencedRuleSets.addAll(tags);
            for (final tag in tags) {
              final entry = ruleSetByTag[tag];
              final tagLower = tag.toLowerCase();
              final nameLower = entry?.name.toLowerCase() ?? '';
              final urlLower = entry?.url.toLowerCase() ?? '';
              if (tagLower.contains('geoip') ||
                  nameLower.contains('geoip') ||
                  urlLower.contains('geoip')) {
                needsResolve = true;
                break;
              }
            }
        }
        if (needsResolve && !resolvedForIpRules) {
          routeRules.add({'action': 'resolve', 'server': 'dns-direct'});
          resolvedForIpRules = true;
        }
        if (rule.action == RouteAction.block) {
          match['action'] = 'reject';
        } else if (rule.action == RouteAction.proxy) {
          match['outbound'] = 'proxy';
        } else {
          match['outbound'] = rule.kind == RuleKind.ruleSet
              ? 'direct'
              : localDirectOutbound;
        }
        routeRules.add(match);
      }
      if (useLocalDns && !addedBuiltinLocalRule) {
        routeRules.add({
          'domain_suffix': localDomainSuffixes,
          'outbound': localDirectOutbound,
        });
      }
    }
    final routeRuleSets = <Map<String, dynamic>>[];
    if (referencedRuleSets.isNotEmpty) {
      for (final tag in referencedRuleSets) {
        final entry = ruleSetByTag[tag];
        if (entry == null) {
          throw ConfigCompileException('引用了不存在的规则集：$tag');
        }
        if (!entry.enabled) {
          throw ConfigCompileException('规则集已停用：${entry.name}');
        }
        if (ruleSetsDirectory == null || ruleSetsDirectory.trim().isEmpty) {
          throw ConfigCompileException('缺少规则集目录，无法引用：${entry.name}');
        }
        if (entry.format != 'binary' && entry.format != 'source') {
          throw ConfigCompileException('规则集格式未知：${entry.name}');
        }
        final path = p.join(ruleSetsDirectory, entry.fileName);
        if (!File(path).existsSync()) {
          throw ConfigCompileException('规则集文件不存在：${entry.name}');
        }
        routeRuleSets.add({
          'type': 'local',
          'tag': tag,
          'format': entry.format,
          'path': path,
        });
      }
    }

    final inbounds = <Map<String, dynamic>>[
      {
        'type': 'mixed',
        'tag': 'mixed-in',
        'listen': '127.0.0.1',
        'listen_port': settings.mixedPort,
      },
    ];
    if (isTun) {
      final autoRoute = settings.tun.autoRoute;
      final tunStack = androidVpn && settings.tun.stack == 'system'
          ? 'gvisor'
          : settings.tun.stack;
      final tunAddresses = androidVpn && dns.strategy == 'ipv4_only'
          ? const ['172.19.0.1/30']
          : const ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'];
      inbounds.add({
        'type': 'tun',
        'tag': 'tun-in',
        if (!androidVpn) 'interface_name': settings.tun.interfaceName,
        'address': tunAddresses,
        'mtu': settings.tun.mtu,
        'auto_route': autoRoute,
        'strict_route': autoRoute && settings.tun.strictRoute,
        'stack': tunStack,
        if (tunExcludeAddresses.isNotEmpty)
          'route_exclude_address': [
            for (final address in tunExcludeAddresses) _asCidr(address),
          ],
        if (androidVpn && settings.androidExcludePackages.isNotEmpty)
          'exclude_package': List<String>.from(settings.androidExcludePackages),
      });
    }

    final route = <String, dynamic>{
      if (routeRules.isNotEmpty) 'rules': routeRules,
      if (routeRuleSets.isNotEmpty) 'rule_set': routeRuleSets,
      'final': needsProxy ? 'proxy' : localDirectOutbound,
      'auto_detect_interface': true,
      'default_domain_resolver': 'dns-direct',
      if (usesProcessRule) 'find_process': true,
    };

    final useFakeIp = isTun && dns.fakeIpEnabled;
    final config = <String, dynamic>{
      'log': {
        'level': _normalizeLogLevel(settings.logLevel),
        'timestamp': true,
      },
      'dns': _dns(
        dns,
        needsProxy,
        useFakeIp,
        useLocalDns: useLocalDns,
        directDomains: directDnsDomains.toList(),
        directSuffixes: directDnsSuffixes.toList(),
        directKeywords: directDnsKeywords.toList(),
      ),
      'inbounds': inbounds,
      'outbounds': outbounds,
      'route': route,
      'experimental': {
        'clash_api': {
          'external_controller': '127.0.0.1:${settings.apiPort}',
          'secret': apiSecret,
        },
      },
    };
    final json = const JsonEncoder.withIndent('  ').convert(config);
    return CompiledConfig(config: config, json: json, warnings: warnings);
  }

  /// Compiles multiple native sing-box profiles into a single temporary probe
  /// configuration so batch latency tests can reuse one sing-box process and
  /// query `/proxies/<tag>/delay` concurrently.
  LatencyProbeConfig compileLatencyProbe({
    required List<ProxyProfile> profiles,
    required DnsConfig dns,
    required int mixedPort,
    required int apiPort,
    required String apiSecret,
  }) {
    _validatePort(mixedPort, '本地代理端口');
    _validatePort(apiPort, '本地控制端口');
    if (apiSecret.trim().isEmpty) {
      throw const ConfigCompileException('本地控制 API 密钥不能为空');
    }

    final outbounds = <Map<String, dynamic>>[];
    final tagByProfileId = <String, String>{};
    var index = 0;
    for (final profile in profiles) {
      if (!profile.enabled) continue;
      if (profile.protocol == ProxyProtocol.ssr ||
          profile.protocol == ProxyProtocol.hysteria1) {
        continue;
      }
      final tag = 'probe-${index++}';
      outbounds.add(_outbound(profile, tag: tag));
      tagByProfileId[profile.id] = tag;
    }
    if (tagByProfileId.isEmpty) {
      throw const ConfigCompileException('没有可用于批量测速的原生 sing-box 节点');
    }
    outbounds.add({'type': 'direct', 'tag': 'direct'});

    final config = <String, dynamic>{
      'log': {'level': 'error', 'timestamp': true},
      'dns': _dns(dns, false, false),
      'inbounds': [
        {
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': mixedPort,
        },
      ],
      'outbounds': outbounds,
      'route': {
        'final': 'direct',
        'auto_detect_interface': true,
        'default_domain_resolver': 'dns-direct',
      },
      'experimental': {
        'clash_api': {
          'external_controller': '127.0.0.1:$apiPort',
          'secret': apiSecret,
        },
      },
    };
    final json = const JsonEncoder.withIndent('  ').convert(config);
    return LatencyProbeConfig(
      compiled: CompiledConfig(config: config, json: json, warnings: const []),
      tagByProfileId: tagByProfileId,
    );
  }

  Map<String, dynamic> _dns(
    DnsConfig dns,
    bool needsProxy,
    bool useFakeIp, {
    bool useLocalDns = false,
    List<String> directDomains = const [],
    List<String> directSuffixes = const [],
    List<String> directKeywords = const [],
  }) {
    final servers = <Map<String, dynamic>>[
      if (useLocalDns) {'type': 'local', 'tag': 'dns-local'},
      {
        'type': 'udp',
        'tag': 'dns-direct',
        'server': dns.directServer,
        'server_port': dns.directPort,
      },
    ];
    if (needsProxy) {
      servers.add({
        'type': 'https',
        'tag': 'dns-proxy',
        'server': dns.remoteServer,
        'server_port': dns.remotePort,
        'path': dns.remotePath,
        'detour': 'proxy',
        'domain_resolver': 'dns-direct',
        'tls': {'enabled': true, 'server_name': dns.remoteServerName},
      });
    }
    final rules = <Map<String, dynamic>>[];
    if (useLocalDns) {
      final suffixes = <String>{...localDomainSuffixes, ...directSuffixes};
      rules.add({
        'domain_suffix': suffixes.toList(),
        'action': 'route',
        'server': 'dns-local',
      });
      if (directDomains.isNotEmpty) {
        rules.add({
          'domain': _singleOrList(directDomains),
          'action': 'route',
          'server': 'dns-local',
        });
      }
      if (directKeywords.isNotEmpty) {
        rules.add({
          'domain_keyword': _singleOrList(directKeywords),
          'action': 'route',
          'server': 'dns-local',
        });
      }
    }
    if (useFakeIp) {
      servers.add({
        'type': 'fakeip',
        'tag': 'dns-fakeip',
        'inet4_range': dns.fakeIpRangeV4,
        'inet6_range': dns.fakeIpRangeV6,
      });
      rules.add({
        'query_type': ['A'],
        'action': 'route',
        'server': 'dns-fakeip',
      });
      rules.add({
        'query_type': ['AAAA', 'HTTPS', 'SVCB'],
        'action': 'reject',
      });
    }
    return {
      'servers': servers,
      if (rules.isNotEmpty) 'rules': rules,
      'final': needsProxy ? 'dns-proxy' : 'dns-direct',
      'strategy': dns.strategy,
    };
  }

  Map<String, dynamic> _outbound(ProxyProfile p, {String tag = 'proxy'}) {
    final outbound = <String, dynamic>{
      'type': p.protocol.name,
      'tag': tag,
      'server': p.server,
      'server_port': p.port,
    };
    switch (p.protocol) {
      case ProxyProtocol.vless:
        outbound['uuid'] = p.uuid;
        if (p.flow.isNotEmpty) outbound['flow'] = p.flow;
      case ProxyProtocol.vmess:
        outbound['uuid'] = p.uuid;
        outbound['security'] = p.security.isEmpty ? 'auto' : p.security;
        outbound['alter_id'] = p.alterId;
      case ProxyProtocol.shadowsocks:
        outbound['method'] = p.method;
        outbound['password'] = p.password;
        if (p.plugin.isNotEmpty) {
          outbound['plugin'] = p.plugin;
          if (p.pluginOpts.isNotEmpty) outbound['plugin_opts'] = p.pluginOpts;
        }
      case ProxyProtocol.trojan:
        outbound['password'] = p.password;
      case ProxyProtocol.hysteria2:
        outbound['password'] = p.password;
        if (p.obfs.isNotEmpty) {
          outbound['obfs'] = {
            'type': p.obfs,
            if (p.obfsPassword.isNotEmpty) 'password': p.obfsPassword,
          };
        }
      case ProxyProtocol.tuic:
        outbound['uuid'] = p.uuid;
        outbound['password'] = p.password;
        outbound['congestion_control'] = p.congestionControl;
        outbound['udp_relay_mode'] = p.udpRelayMode;
        if (p.zeroRttHandshake) outbound['zero_rtt_handshake'] = true;
      case ProxyProtocol.ssr:
      case ProxyProtocol.hysteria1:
        throw const ConfigCompileException(
          'SSR/Hysteria v1 节点需要由 mihomo 辅助核心承载',
        );
    }
    if (p.tls.enabled) {
      outbound['tls'] = _tls(p.tls);
    }
    final transport = _transport(p.transport);
    if (transport != null) outbound['transport'] = transport;
    return outbound;
  }

  Map<String, dynamic> _tls(ProfileTls tls) {
    final result = <String, dynamic>{'enabled': true};
    if (tls.serverName.isNotEmpty) result['server_name'] = tls.serverName;
    if (tls.insecure) result['insecure'] = true;
    if (tls.disableSni) result['disable_sni'] = true;
    if (tls.alpn.isNotEmpty) result['alpn'] = List<String>.from(tls.alpn);
    final fingerprint = tls.realityEnabled && tls.fingerprint.isEmpty
        ? 'chrome'
        : tls.fingerprint;
    if (fingerprint.isNotEmpty) {
      result['utls'] = {'enabled': true, 'fingerprint': fingerprint};
    }
    if (tls.realityEnabled) {
      result['reality'] = {
        'enabled': true,
        'public_key': tls.realityPublicKey,
        'short_id': tls.realityShortId,
      };
    }
    return result;
  }

  Map<String, dynamic>? _transport(ProfileTransport transport) {
    switch (transport.type) {
      case 'ws':
        return {
          'type': 'ws',
          'path': transport.path.isEmpty ? '/' : transport.path,
          if (transport.host.isNotEmpty) 'headers': {'Host': transport.host},
        };
      case 'grpc':
        return {
          'type': 'grpc',
          if (transport.serviceName.isNotEmpty)
            'service_name': transport.serviceName,
        };
      case 'http':
        return {
          'type': 'http',
          if (transport.host.isNotEmpty) 'host': [transport.host],
          'path': transport.path.isEmpty ? '/' : transport.path,
        };
      case 'httpupgrade':
        return {
          'type': 'httpupgrade',
          if (transport.host.isNotEmpty) 'host': transport.host,
          'path': transport.path.isEmpty ? '/' : transport.path,
        };
      default:
        return null;
    }
  }

  Object _singleOrList<T extends Object>(List<T> values) {
    return values.length == 1 ? values.first : values;
  }

  List<String> _splitStringValues(String value) {
    return value
        .split(RegExp(r'[,，;；\n]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  List<String> _normalizeDomainValues(String value) {
    final result = <String>[];
    for (final raw in value.split(RegExp(r'[,，;；\s]+'))) {
      var item = raw.trim();
      if (item.isEmpty) continue;
      if (item.contains('://')) {
        final uri = Uri.tryParse(item);
        if (uri != null && uri.host.isNotEmpty) {
          item = uri.host;
        } else {
          item = item.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '');
        }
      }
      final slashIndex = item.indexOf('/');
      if (slashIndex >= 0) item = item.substring(0, slashIndex);
      final queryIndex = item.indexOf('?');
      if (queryIndex >= 0) item = item.substring(0, queryIndex);
      final hashIndex = item.indexOf('#');
      if (hashIndex >= 0) item = item.substring(0, hashIndex);
      final colonIndex = item.lastIndexOf(':');
      if (colonIndex > 0 && !item.contains(']')) {
        final maybePort = int.tryParse(item.substring(colonIndex + 1));
        if (maybePort != null) {
          item = item.substring(0, colonIndex);
        }
      }
      while (item.startsWith('*.') || item.startsWith('.')) {
        item = item.startsWith('*.') ? item.substring(2) : item.substring(1);
      }
      while (item.endsWith('.')) {
        item = item.substring(0, item.length - 1);
      }
      item = item.trim().toLowerCase();
      if (item.isNotEmpty) result.add(item);
    }
    return result;
  }

  List<String> _normalizeKeywordValues(String value) {
    return value
        .split(RegExp(r'[,，;；\n]'))
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  List<String> _normalizeCidrValues(String value) {
    return value
        .split(RegExp(r'[,，;；\s]+'))
        .map(_asCidr)
        .where((e) => e.isNotEmpty)
        .toList();
  }

  String _asCidr(String value) {
    final address = value.trim();
    if (address.isEmpty || address.contains('/')) return address;
    final parsed = InternetAddress.tryParse(address);
    if (parsed == null) return address;
    return parsed.type == InternetAddressType.IPv6
        ? '$address/128'
        : '$address/32';
  }

  Object _parsePorts(String value) {
    final tokens = value
        .split(RegExp(r'[,，;；\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (tokens.isEmpty) {
      throw ConfigCompileException('端口规则无效：$value');
    }
    final ports = <int>[];
    for (final token in tokens) {
      final port = int.tryParse(token);
      if (port == null || port < 1 || port > 65535) {
        throw ConfigCompileException('端口规则无效：$value');
      }
      ports.add(port);
    }
    return ports.length == 1 ? ports.first : ports;
  }

  void _validatePort(int port, String label) {
    if (port < 1 || port > 65535) {
      throw ConfigCompileException('$label无效：$port');
    }
  }

  String _normalizeLogLevel(String level) {
    const allowed = {
      'trace',
      'debug',
      'info',
      'warn',
      'error',
      'fatal',
      'panic',
    };
    final value = level.toLowerCase();
    return allowed.contains(value) ? value : 'info';
  }
}
