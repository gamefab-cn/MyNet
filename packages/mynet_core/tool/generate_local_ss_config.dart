import 'dart:io';

import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

/// Generates a client config pointed at a local Shadowsocks test server.
///
/// Usage: `dart run tool/generate_local_ss_config.dart <output.json>`
Future<void> main(List<String> args) async {
  final output = args.isEmpty
      ? p.join(Directory.current.path, 'local_ss_client.json')
      : args.first;
  final profile = ProxyProfile(
    id: 'local-ss',
    name: 'Local SS',
    protocol: ProxyProtocol.shadowsocks,
    server: '127.0.0.1',
    port: 18388,
    method: 'aes-128-gcm',
    password: 'local-test-password',
  );
  final compiled = const ConfigCompiler().compile(
    settings: AppSettings(
      activeProfileId: profile.id,
      routingMode: RoutingMode.global,
      proxyMode: ProxyMode.systemProxy,
      mixedPort: 18081,
      apiPort: 19091,
    ),
    profiles: [profile],
    routing: RoutingConfig(),
    dns: DnsConfig(),
    apiSecret: 'local-e2e-secret',
  );
  File(output).writeAsStringSync(compiled.json);
  stdout.writeln(output);
}
