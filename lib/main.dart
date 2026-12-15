import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mynet_core/mynet_core.dart';

import 'app.dart';
import 'app_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final singleInstance = WindowsSingleInstance();
  if (!singleInstance.acquire()) {
    stderr.writeln('MyNet 已在运行。');
    exit(0);
  }
  final controller = AppController();
  await controller.initialize();
  runApp(
    MyNetApp(
      controller: controller,
      singleInstance: singleInstance,
      startMinimized: Platform.executableArguments.contains('--minimized'),
    ),
  );
}
