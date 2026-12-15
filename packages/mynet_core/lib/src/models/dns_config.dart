class DnsConfig {
  static const int currentSchemaVersion = 1;

  int schemaVersion;
  String remoteServer;
  int remotePort;
  String remoteServerName;
  String remotePath;
  String directServer;
  int directPort;
  String strategy;
  bool fakeIpEnabled;
  String fakeIpRangeV4;
  String fakeIpRangeV6;

  DnsConfig({
    this.schemaVersion = currentSchemaVersion,
    this.remoteServer = '1.1.1.1',
    this.remotePort = 443,
    this.remoteServerName = 'cloudflare-dns.com',
    this.remotePath = '/dns-query',
    this.directServer = '223.5.5.5',
    this.directPort = 53,
    // IPv4-only DNS keeps TUN usable on dual-stack machines without working
    // IPv6 upstream connectivity (an AAAA answer would otherwise be routed
    // into the tunnel and fail instead of falling back).
    this.strategy = 'ipv4_only',
    this.fakeIpEnabled = true,
    this.fakeIpRangeV4 = '198.18.0.0/15',
    this.fakeIpRangeV6 = 'fc00::/18',
  });

  factory DnsConfig.fromJson(Map<String, dynamic> json) {
    return DnsConfig(
      schemaVersion:
          (json['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion,
      remoteServer: json['remoteServer'] as String? ?? '1.1.1.1',
      remotePort: (json['remotePort'] as num?)?.toInt() ?? 443,
      remoteServerName:
          json['remoteServerName'] as String? ?? 'cloudflare-dns.com',
      remotePath: json['remotePath'] as String? ?? '/dns-query',
      directServer: json['directServer'] as String? ?? '223.5.5.5',
      directPort: (json['directPort'] as num?)?.toInt() ?? 53,
      strategy: json['strategy'] as String? ?? 'ipv4_only',
      fakeIpEnabled: json['fakeIpEnabled'] as bool? ?? true,
      fakeIpRangeV4: json['fakeIpRangeV4'] as String? ?? '198.18.0.0/15',
      fakeIpRangeV6: json['fakeIpRangeV6'] as String? ?? 'fc00::/18',
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'remoteServer': remoteServer,
    'remotePort': remotePort,
    'remoteServerName': remoteServerName,
    'remotePath': remotePath,
    'directServer': directServer,
    'directPort': directPort,
    'strategy': strategy,
    'fakeIpEnabled': fakeIpEnabled,
    'fakeIpRangeV4': fakeIpRangeV4,
    'fakeIpRangeV6': fakeIpRangeV6,
  };

  DnsConfig copyWith({
    String? remoteServer,
    int? remotePort,
    String? remoteServerName,
    String? remotePath,
    String? directServer,
    int? directPort,
    String? strategy,
    bool? fakeIpEnabled,
    String? fakeIpRangeV4,
    String? fakeIpRangeV6,
  }) {
    return DnsConfig(
      schemaVersion: schemaVersion,
      remoteServer: remoteServer ?? this.remoteServer,
      remotePort: remotePort ?? this.remotePort,
      remoteServerName: remoteServerName ?? this.remoteServerName,
      remotePath: remotePath ?? this.remotePath,
      directServer: directServer ?? this.directServer,
      directPort: directPort ?? this.directPort,
      strategy: strategy ?? this.strategy,
      fakeIpEnabled: fakeIpEnabled ?? this.fakeIpEnabled,
      fakeIpRangeV4: fakeIpRangeV4 ?? this.fakeIpRangeV4,
      fakeIpRangeV6: fakeIpRangeV6 ?? this.fakeIpRangeV6,
    );
  }
}
