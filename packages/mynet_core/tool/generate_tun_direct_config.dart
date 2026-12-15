import 'dart:io';

import 'package:mynet_core/mynet_core.dart';

/// Generates a TUN + direct rule config used for the elevated helper spike.
Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: generate_tun_direct_config.dart <output.json>');
    exit(64);
  }
  final compiled = const ConfigCompiler().compile(
    settings: AppSettings(
      routingMode: RoutingMode.direct,
      proxyMode: ProxyMode.tun,
      mixedPort: 18082,
      apiPort: 19092,
    ),
    profiles: [],
    routing: RoutingConfig(),
    dns: DnsConfig(),
    apiSecret: 'tun-spike-secret',
  );
  File(args.first).writeAsStringSync(compiled.json);
  stdout.writeln(args.first);
}
