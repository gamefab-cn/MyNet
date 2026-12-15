import 'dart:io';

import 'package:mynet_helper/helper_server.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  final dataDir = _readArgument(args, '--data-dir');
  if (dataDir == null || dataDir.trim().isEmpty) {
    stderr.writeln('用法：mynet-helper --data-dir <MyNet 数据目录>');
    exit(64);
  }
  final absoluteDataDir = p.normalize(p.absolute(dataDir));
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final coreDir = p.join(exeDir, 'core');
  final server = MyNetHelperServer(
    dataDir: Directory(absoluteDataDir),
    corePath: p.join(coreDir, 'sing-box.exe'),
    coreWorkingDirectory: coreDir,
    logFile: File(p.join(absoluteDataDir, 'runtime', 'helper.log')),
  );
  await server.start();
  await server.done;
  exit(0);
}

String? _readArgument(List<String> args, String name) {
  for (var i = 0; i < args.length; i++) {
    if (args[i] == name && i + 1 < args.length) return args[i + 1];
    if (args[i].startsWith('$name=')) return args[i].substring(name.length + 1);
  }
  return null;
}
