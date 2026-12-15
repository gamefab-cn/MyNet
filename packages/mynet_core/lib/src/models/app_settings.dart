import 'hotkey_spec.dart';

enum RoutingMode {
  rule,
  global,
  direct;

  static RoutingMode fromWire(String? value) {
    return RoutingMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => RoutingMode.rule,
    );
  }
}

enum ProxyMode {
  systemProxy,
  tun;

  String get wire => this == ProxyMode.systemProxy ? 'system' : 'tun';

  static ProxyMode fromWire(String? value) {
    return value == 'tun' ? ProxyMode.tun : ProxyMode.systemProxy;
  }
}

class TunSettings {
  String interfaceName;
  int mtu;
  String stack;
  bool autoRoute;
  bool strictRoute;

  TunSettings({
    this.interfaceName = 'YunSuo',
    this.mtu = 9000,
    this.stack = 'system',
    this.autoRoute = true,
    this.strictRoute = true,
  });

  factory TunSettings.fromJson(Map<String, dynamic> json) {
    final stack = json['stack'] as String? ?? 'system';
    return TunSettings(
      interfaceName: json['interfaceName'] as String? ?? 'YunSuo',
      mtu: (json['mtu'] as num?)?.toInt() ?? 9000,
      stack: const {'system', 'gvisor', 'mixed'}.contains(stack)
          ? stack
          : 'system',
      autoRoute: json['autoRoute'] as bool? ?? true,
      strictRoute: json['strictRoute'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    'interfaceName': interfaceName,
    'mtu': mtu,
    'stack': stack,
    'autoRoute': autoRoute,
    'strictRoute': strictRoute,
  };

  TunSettings copy() => TunSettings(
    interfaceName: interfaceName,
    mtu: mtu,
    stack: stack,
    autoRoute: autoRoute,
    strictRoute: strictRoute,
  );
}

class AppSettings {
  static const int currentSchemaVersion = 1;

  int schemaVersion;
  String? activeProfileId;
  RoutingMode routingMode;
  ProxyMode proxyMode;
  int mixedPort;
  int apiPort;
  bool launchAtStartup;
  bool closeToTray;
  bool killSwitch;
  bool autoCheckUpdates;
  String updateManifestUrl;
  String logLevel;
  String systemProxyBypass;
  TunSettings tun;
  RoutingHotkeys routingHotkeys;
  List<String> androidExcludePackages;

  AppSettings({
    this.schemaVersion = currentSchemaVersion,
    this.activeProfileId,
    this.routingMode = RoutingMode.rule,
    this.proxyMode = ProxyMode.systemProxy,
    this.mixedPort = 2080,
    this.apiPort = 19090,
    this.launchAtStartup = false,
    this.closeToTray = true,
    this.killSwitch = false,
    this.autoCheckUpdates = true,
    this.updateManifestUrl = '',
    this.logLevel = 'info',
    this.systemProxyBypass =
        '<local>;localhost;127.0.0.1;10.*;172.16.*;192.168.*',
    TunSettings? tun,
    RoutingHotkeys? routingHotkeys,
    List<String>? androidExcludePackages,
  }) : tun = tun ?? TunSettings(),
       routingHotkeys = routingHotkeys ?? RoutingHotkeys(),
       androidExcludePackages = List<String>.from(
         androidExcludePackages ?? const [],
       );

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      schemaVersion:
          (json['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion,
      activeProfileId: json['activeProfileId'] as String?,
      routingMode: RoutingMode.fromWire(json['routingMode'] as String?),
      proxyMode: ProxyMode.fromWire(json['proxyMode'] as String?),
      mixedPort: (json['mixedPort'] as num?)?.toInt() ?? 2080,
      apiPort: (json['apiPort'] as num?)?.toInt() ?? 19090,
      launchAtStartup: json['launchAtStartup'] as bool? ?? false,
      closeToTray: json['closeToTray'] as bool? ?? true,
      killSwitch: json['killSwitch'] as bool? ?? false,
      autoCheckUpdates: json['autoCheckUpdates'] as bool? ?? true,
      updateManifestUrl: json['updateManifestUrl'] as String? ?? '',
      logLevel: json['logLevel'] as String? ?? 'info',
      systemProxyBypass:
          json['systemProxyBypass'] as String? ??
          '<local>;localhost;127.0.0.1;10.*;172.16.*;192.168.*',
      tun: json['tun'] is Map<String, dynamic>
          ? TunSettings.fromJson(json['tun'] as Map<String, dynamic>)
          : TunSettings(),
      routingHotkeys: json['routingHotkeys'] is Map<String, dynamic>
          ? RoutingHotkeys.fromJson(
              json['routingHotkeys'] as Map<String, dynamic>,
            )
          : RoutingHotkeys(),
      androidExcludePackages:
          (json['androidExcludePackages'] as List?)
              ?.whereType<String>()
              .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'activeProfileId': activeProfileId,
    'routingMode': routingMode.name,
    'proxyMode': proxyMode.wire,
    'mixedPort': mixedPort,
    'apiPort': apiPort,
    'launchAtStartup': launchAtStartup,
    'closeToTray': closeToTray,
    'killSwitch': killSwitch,
    'autoCheckUpdates': autoCheckUpdates,
    'updateManifestUrl': updateManifestUrl,
    'logLevel': logLevel,
    'systemProxyBypass': systemProxyBypass,
    'tun': tun.toJson(),
    'routingHotkeys': routingHotkeys.toJson(),
    'androidExcludePackages': androidExcludePackages,
  };
}
