import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mynet/app_controller.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

/// End-to-end controller test. Requires:
/// - local Shadowsocks server on 127.0.0.1:18388 (password is local-test-password)
/// - local HTTP target on 127.0.0.1:18080 serving hello.txt = mynet-local-e2e-ok
/// - MYNET_E2E=1
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'controller connects through system proxy and restores it on disconnect',
    () async {
      if (Platform.environment['MYNET_E2E'] != '1') return;
      // Disable the test binding's HTTP mock so Clash API health probes work.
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
      final temp = Directory.systemTemp.createTempSync('mynet_controller_e2e_');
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
        controller.settings
          ..activeProfileId = profile.id
          ..routingMode = RoutingMode.global
          ..proxyMode = ProxyMode.systemProxy
          ..mixedPort = 18081
          ..apiPort = 19093;
        controller.store.saveProfiles(controller.profiles);
        controller.store.saveSettings(controller.settings);

        await controller.connect();
        expect(controller.connected, isTrue, reason: controller.error);
        expect(
          controller.systemProxy.readBackup()?.appliedProxyServer,
          '127.0.0.1:18081',
        );
        final registry = WindowsSystemProxyRegistry();
        expect(registry.read().enabled, isTrue);
        expect(registry.read().proxyServer, '127.0.0.1:18081');

        final curl = await Process.run('curl.exe', [
          '-sS',
          '--max-time',
          '12',
          '-x',
          'http://127.0.0.1:18081',
          'http://127.0.0.1:18080/hello.txt',
        ]);
        expect(
          curl.stdout.toString().trim(),
          'mynet-local-e2e-ok',
          reason: curl.stderr.toString(),
        );

        await controller.disconnect();
        expect(controller.connected, isFalse);
        expect(controller.systemProxy.readBackup(), isNull);
        expect(registry.read().proxyServer, isNot('127.0.0.1:18081'));
      } finally {
        try {
          await controller.disconnect();
        } catch (_) {}
        if (controller.systemProxy.readBackup() != null) {
          try {
            controller.systemProxy.disable();
          } catch (_) {}
        }
        await controller.shutdown();
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
