import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mynet_core/mynet_core.dart';

import 'app.dart';
import 'app_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  WindowsSingleInstance? singleInstance;
  if (Platform.isWindows) {
    final instance = WindowsSingleInstance();
    if (!instance.acquire()) {
      stderr.writeln('云梭 已在运行。');
      exit(0);
    }
    singleInstance = instance;
  }
  final controller = AppController();
  await controller.initialize();
  runApp(
    MyNetApp(
      controller: controller,
      singleInstance: singleInstance,
      startMinimized:
          Platform.isWindows &&
          Platform.executableArguments.contains('--minimized'),
    ),
  );
}
