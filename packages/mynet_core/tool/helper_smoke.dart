import 'dart:io';

import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

/// Developer smoke test for the UAC helper client.
///
/// Usage: `dart run tool/helper_smoke.dart <stage-dir> <config.json>`
Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('usage: helper_smoke.dart <stage-dir> <config.json>');
    exit(64);
  }
  final stageDir = Directory(p.normalize(p.absolute(args[0])));
  final dataDir = Directory(p.join(stageDir.path, 'data'));
  final configPath = p.normalize(p.absolute(args[1]));
  final client = HelperClient(
    dataDir: dataDir,
    helperExePath: p.join(stageDir.path, 'mynet-helper.exe'),
  );
  try {
    final started = await client.ensureStarted();
    stdout.writeln('helper started: ${started.toJson()}');
    final running = await client.startTunnel(configPath: configPath);
    stdout.writeln('tunnel: ${running.toJson()}');
    await Future<void>.delayed(const Duration(seconds: 2));
    final status = await client.status();
    stdout.writeln('status: ${status.toJson()}');
    await client.stop();
    stdout.writeln('stopped');
  } finally {
    client.close();
  }
}
