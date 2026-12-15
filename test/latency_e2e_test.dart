import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mynet/app_controller.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

/// Reports a real HTTP delay by starting a temporary sing-box session.
/// Requires MYNET_E2E_LATENCY=1 and a local SS server on 127.0.0.1:18388.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'temporary latency session reports real HTTP delay through the node',
    () async {
      if (Platform.environment['MYNET_E2E_LATENCY'] != '1') return;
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
      final temp = Directory.systemTemp.createTempSync('mynet_latency_e2e_');
      final controller = AppController(
        dataDirOverride: temp.path,
        exeDirOverride: debugDir,
      );
      await controller.initialize();
      try {
        final profile = ProxyProfile(
          id: 'local-ss',
          name: 'Local SS',
          protocol: ProxyProtocol.shadowsocks,
          server: '127.0.0.1',
          port: 18388,
          method: 'aes-128-gcm',
          password: 'local-test-password',
        )..refreshSourceKey();
        controller.profiles.add(profile);
        await controller.testLatency(profile.id);
        expect(controller.latencyTesting, isEmpty);
        expect(
          controller.latencyResults[profile.id],
          isNotNull,
          reason: controller.logs.join('\n'),
        );
        expect(controller.latencyResults[profile.id]!, greaterThanOrEqualTo(0));
      } finally {
        await controller.shutdown();
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
