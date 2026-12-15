import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../util/ids.dart';

enum ProxyProtocol {
  vless,
  vmess,
  shadowsocks,
  ssr,
  trojan,
  hysteria1,
  hysteria2,
  tuic;

  static ProxyProtocol? tryParse(String value) {
    for (final p in ProxyProtocol.values) {
      if (p.name == value) return p;
    }
    return null;
  }
}

class ProfileTransport {
  String type;
  String path;
  String host;
  String serviceName;

  ProfileTransport({
    this.type = 'none',
    this.path = '',
    this.host = '',
    this.serviceName = '',
  });

  factory ProfileTransport.fromJson(Map<String, dynamic> json) {
    return ProfileTransport(
      type: json['type'] as String? ?? 'none',
      path: json['path'] as String? ?? '',
      host: json['host'] as String? ?? '',
      serviceName: json['serviceName'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type,
    'path': path,
    'host': host,
    'serviceName': serviceName,
  };

  ProfileTransport copy() => ProfileTransport(
    type: type,
    path: path,
    host: host,
    serviceName: serviceName,
  );
}

class ProfileTls {
  bool enabled;
  String serverName;
  bool insecure;
  List<String> alpn;
  String fingerprint;
  bool disableSni;
  bool realityEnabled;
  String realityPublicKey;
  String realityShortId;

  ProfileTls({
    this.enabled = false,
    this.serverName = '',
    this.insecure = false,
    List<String>? alpn,
    this.fingerprint = '',
    this.disableSni = false,
    this.realityEnabled = false,
    this.realityPublicKey = '',
    this.realityShortId = '',
  }) : alpn = alpn ?? [];

  factory ProfileTls.fromJson(Map<String, dynamic> json) {
    return ProfileTls(
      enabled: json['enabled'] as bool? ?? false,
      serverName: json['serverName'] as String? ?? '',
      insecure: json['insecure'] as bool? ?? false,
      alpn: (json['alpn'] as List?)?.whereType<String>().toList() ?? [],
      fingerprint: json['fingerprint'] as String? ?? '',
      disableSni: json['disableSni'] as bool? ?? false,
      realityEnabled: json['realityEnabled'] as bool? ?? false,
      realityPublicKey: json['realityPublicKey'] as String? ?? '',
      realityShortId: json['realityShortId'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'serverName': serverName,
    'insecure': insecure,
    'alpn': alpn,
    'fingerprint': fingerprint,
    'disableSni': disableSni,
    'realityEnabled': realityEnabled,
    'realityPublicKey': realityPublicKey,
    'realityShortId': realityShortId,
  };

  ProfileTls copy() => ProfileTls(
    enabled: enabled,
    serverName: serverName,
    insecure: insecure,
    alpn: List<String>.from(alpn),
    fingerprint: fingerprint,
    disableSni: disableSni,
    realityEnabled: realityEnabled,
    realityPublicKey: realityPublicKey,
    realityShortId: realityShortId,
  );
}

class ProxyProfile {
  String id;
  String name;
  ProxyProtocol protocol;
  String server;
  int port;

  String uuid;
  String password;
  String method;
  String flow;
  int alterId;
  String security;

  String obfs;
  String obfsPassword;
  String plugin;
  String pluginOpts;

  String congestionControl;
  String udpRelayMode;
  bool zeroRttHandshake;

  String ssrProtocol;
  String ssrProtocolParam;
  String ssrObfs;
  String ssrObfsParam;

  int upMbps;
  int downMbps;
  String hysteriaProtocol;
  String hysteriaObfs;
  String hysteriaObfsParam;
  String hysteriaPorts;

  ProfileTransport transport;
  ProfileTls tls;

  bool enabled;
  bool favorite;
  String? subscriptionId;
  String sourceKey;
  String createdAt;

  ProxyProfile({
    String? id,
    required this.name,
    required this.protocol,
    required this.server,
    required this.port,
    this.uuid = '',
    this.password = '',
    this.method = '',
    this.flow = '',
    this.alterId = 0,
    this.security = 'auto',
    this.obfs = '',
    this.obfsPassword = '',
    this.plugin = '',
    this.pluginOpts = '',
    this.congestionControl = 'bbr',
    this.udpRelayMode = 'native',
    this.zeroRttHandshake = false,
    this.ssrProtocol = 'origin',
    this.ssrProtocolParam = '',
    this.ssrObfs = 'plain',
    this.ssrObfsParam = '',
    this.upMbps = 10,
    this.downMbps = 100,
    this.hysteriaProtocol = 'udp',
    this.hysteriaObfs = '',
    this.hysteriaObfsParam = '',
    this.hysteriaPorts = '',
    ProfileTransport? transport,
    ProfileTls? tls,
    this.enabled = true,
    this.favorite = false,
    this.subscriptionId,
    this.sourceKey = '',
    String? createdAt,
  }) : id = id ?? newId('node'),
       transport = transport ?? ProfileTransport(),
       tls = tls ?? ProfileTls(),
       createdAt = createdAt ?? DateTime.now().toUtc().toIso8601String();

  factory ProxyProfile.fromJson(Map<String, dynamic> json) {
    final protocol = ProxyProtocol.tryParse(json['protocol'] as String? ?? '');
    if (protocol == null) {
      throw FormatException('未知节点协议: ${json['protocol']}');
    }
    return ProxyProfile(
      id: json['id'] as String?,
      name: json['name'] as String? ?? '',
      protocol: protocol,
      server: json['server'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? 0,
      uuid: json['uuid'] as String? ?? '',
      password: json['password'] as String? ?? '',
      method: json['method'] as String? ?? '',
      flow: json['flow'] as String? ?? '',
      alterId: (json['alterId'] as num?)?.toInt() ?? 0,
      security: json['security'] as String? ?? 'auto',
      obfs: json['obfs'] as String? ?? '',
      obfsPassword: json['obfsPassword'] as String? ?? '',
      plugin: json['plugin'] as String? ?? '',
      pluginOpts: json['pluginOpts'] as String? ?? '',
      congestionControl: json['congestionControl'] as String? ?? 'bbr',
      udpRelayMode: json['udpRelayMode'] as String? ?? 'native',
      zeroRttHandshake: json['zeroRttHandshake'] as bool? ?? false,
      ssrProtocol: json['ssrProtocol'] as String? ?? 'origin',
      ssrProtocolParam: json['ssrProtocolParam'] as String? ?? '',
      ssrObfs: json['ssrObfs'] as String? ?? 'plain',
      ssrObfsParam: json['ssrObfsParam'] as String? ?? '',
      upMbps: (json['upMbps'] as num?)?.toInt() ?? 10,
      downMbps: (json['downMbps'] as num?)?.toInt() ?? 100,
      hysteriaProtocol: json['hysteriaProtocol'] as String? ?? 'udp',
      hysteriaObfs: json['hysteriaObfs'] as String? ?? '',
      hysteriaObfsParam: json['hysteriaObfsParam'] as String? ?? '',
      hysteriaPorts: json['hysteriaPorts'] as String? ?? '',
      transport: json['transport'] is Map<String, dynamic>
          ? ProfileTransport.fromJson(json['transport'] as Map<String, dynamic>)
          : ProfileTransport(),
      tls: json['tls'] is Map<String, dynamic>
          ? ProfileTls.fromJson(json['tls'] as Map<String, dynamic>)
          : ProfileTls(),
      enabled: json['enabled'] as bool? ?? true,
      favorite: json['favorite'] as bool? ?? false,
      subscriptionId: json['subscriptionId'] as String?,
      sourceKey: json['sourceKey'] as String? ?? '',
      createdAt: json['createdAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol.name,
    'server': server,
    'port': port,
    'uuid': uuid,
    'password': password,
    'method': method,
    'flow': flow,
    'alterId': alterId,
    'security': security,
    'obfs': obfs,
    'obfsPassword': obfsPassword,
    'plugin': plugin,
    'pluginOpts': pluginOpts,
    'congestionControl': congestionControl,
    'udpRelayMode': udpRelayMode,
    'zeroRttHandshake': zeroRttHandshake,
    'ssrProtocol': ssrProtocol,
    'ssrProtocolParam': ssrProtocolParam,
    'ssrObfs': ssrObfs,
    'ssrObfsParam': ssrObfsParam,
    'upMbps': upMbps,
    'downMbps': downMbps,
    'hysteriaProtocol': hysteriaProtocol,
    'hysteriaObfs': hysteriaObfs,
    'hysteriaObfsParam': hysteriaObfsParam,
    'hysteriaPorts': hysteriaPorts,
    'transport': transport.toJson(),
    'tls': tls.toJson(),
    'enabled': enabled,
    'favorite': favorite,
    'subscriptionId': subscriptionId,
    'sourceKey': sourceKey,
    'createdAt': createdAt,
  };

  String get displayName => name.trim().isEmpty ? '$server:$port' : name.trim();

  ProxyProfile copy({bool keepIdentity = true}) {
    return ProxyProfile(
      id: keepIdentity ? id : null,
      name: name,
      protocol: protocol,
      server: server,
      port: port,
      uuid: uuid,
      password: password,
      method: method,
      flow: flow,
      alterId: alterId,
      security: security,
      obfs: obfs,
      obfsPassword: obfsPassword,
      plugin: plugin,
      pluginOpts: pluginOpts,
      congestionControl: congestionControl,
      udpRelayMode: udpRelayMode,
      zeroRttHandshake: zeroRttHandshake,
      ssrProtocol: ssrProtocol,
      ssrProtocolParam: ssrProtocolParam,
      ssrObfs: ssrObfs,
      ssrObfsParam: ssrObfsParam,
      upMbps: upMbps,
      downMbps: downMbps,
      hysteriaProtocol: hysteriaProtocol,
      hysteriaObfs: hysteriaObfs,
      hysteriaObfsParam: hysteriaObfsParam,
      hysteriaPorts: hysteriaPorts,
      transport: transport.copy(),
      tls: tls.copy(),
      enabled: enabled,
      favorite: favorite,
      subscriptionId: subscriptionId,
      sourceKey: sourceKey,
      createdAt: createdAt,
    );
  }

  /// Stable identity used to preserve user metadata across subscription updates.
  String computeSourceKey() {
    final parts = <String>[
      protocol.name,
      server.toLowerCase(),
      port.toString(),
      uuid,
      password,
      method,
      flow,
      alterId.toString(),
      security,
      obfs,
      obfsPassword,
      plugin,
      pluginOpts,
      ssrProtocol,
      ssrProtocolParam,
      ssrObfs,
      ssrObfsParam,
      upMbps.toString(),
      downMbps.toString(),
      hysteriaProtocol,
      hysteriaObfs,
      hysteriaObfsParam,
      hysteriaPorts,
      transport.type,
      transport.path,
      transport.host.toLowerCase(),
      transport.serviceName,
      tls.enabled.toString(),
      tls.serverName.toLowerCase(),
      tls.insecure.toString(),
      tls.disableSni.toString(),
      tls.alpn.join(','),
      tls.fingerprint,
      tls.realityEnabled.toString(),
      tls.realityPublicKey,
      tls.realityShortId,
    ];
    return sha256.convert(utf8.encode(parts.join('\u0000'))).toString();
  }

  void refreshSourceKey() {
    sourceKey = computeSourceKey();
  }
}
