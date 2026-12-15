import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mynet/app_controller.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

/// Full TUN path through AppController -> UAC helper -> sing-box.
///
/// Gated by MYNET_E2E_TUN=1 because it temporarily changes system routing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'controller connects in TUN mode and cleans up after disconnect',
    () async {
      if (Platform.environment['MYNET_E2E_TUN'] != '1') return;
      HttpOverrides.global = null;
      final root = Directory.current.path;
      final debugDir = p.join(
        root,
        'build',
        'windows',
        'x64',
        'runner',
        'Debug',
      );
      final temp = Directory.systemTemp.createTempSync('mynet_tun_e2e_');
      final controller = AppController(
        dataDirOverride: temp.path,
        exeDirOverride: debugDir,
      );
      await controller.initialize();
      try {
        controller.settings
          ..routingMode = RoutingMode.direct
          ..proxyMode = ProxyMode.tun
          ..mixedPort = 18082
          ..apiPort = 19092;
        controller.store.saveSettings(controller.settings);
        await controller.connect();
        expect(controller.connected, isTrue, reason: controller.error);
        expect(controller.connectedMode, ProxyMode.tun);

        await Future<void>.delayed(const Duration(seconds: 4));
        expect(
          controller.connected,
          isTrue,
          reason: 'TUN heartbeat failed: ${controller.error}',
        );
        final curl = await Process.run('curl.exe', [
          '-sS',
          '--max-time',
          '15',
          '-o',
          'NUL',
          '-w',
          '%{http_code}',
          'https://example.com',
        ]);
        expect(
          curl.stdout.toString().trim(),
          '200',
          reason: curl.stderr.toString(),
        );

        await controller.disconnect();
        expect(controller.connected, isFalse);
        await Future<void>.delayed(const Duration(seconds: 2));
      } finally {
        try {
          await controller.disconnect();
        } catch (_) {}
        try {
          await controller.shutdown();
        } catch (_) {}
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
