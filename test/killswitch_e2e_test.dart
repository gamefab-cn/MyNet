import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mynet/app_controller.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

/// Gated destructive test: briefly blocks Windows outbound traffic with the
/// MyNetKillSwitch firewall rule, then releases it.
/// Requires MYNET_E2E_KILLSWITCH=1 and an elevated test process.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'TUN core loss trips Kill Switch firewall rule and release restores network',
    () async {
      if (Platform.environment['MYNET_E2E_KILLSWITCH'] != '1') return;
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
      final temp = Directory.systemTemp.createTempSync('mynet_killswitch_e2e_');
      final controller = AppController(
        dataDirOverride: temp.path,
        exeDirOverride: debugDir,
      );
      await controller.initialize();
      try {
        controller.settings
          ..routingMode = RoutingMode.direct
          ..proxyMode = ProxyMode.tun
          ..killSwitch = true
          ..mixedPort = 18082
          ..apiPort = 19092;
        controller.store.saveSettings(controller.settings);
        await controller.connect();
        expect(controller.connected, isTrue, reason: controller.error);
        final started = await controller.helper.status();
        expect(started.running, isTrue);
        expect(started.corePid, isNotNull);

        final killed = Process.killPid(started.corePid!);
        expect(killed, isTrue);

        // Wait for the helper to block and for the UI heartbeat to notice.
        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (!controller.killSwitchTripped && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        expect(controller.killSwitchTripped, isTrue);

        final rule = await Process.run('netsh', [
          'advfirewall',
          'firewall',
          'show',
          'rule',
          'name=MyNetKillSwitch',
        ]);
        if (rule.exitCode != 0) {
          // Diagnostics for a failed trip before the temporary directory is removed.
          // ignore: avoid_print
          print('controller logs:\n${controller.logs.join('\n')}');
          final helperLog = File(
            p.join(temp.path, 'runtime', 'helper.log'),
          );
          if (helperLog.existsSync()) {
            // ignore: avoid_print
            print('helper log:\n${helperLog.readAsStringSync()}');
          }
          final ksState = File(
            p.join(temp.path, 'runtime', 'killswitch_state.json'),
          );
          if (ksState.existsSync()) {
            // ignore: avoid_print
            print('killswitch state:\n${ksState.readAsStringSync()}');
          }
          // ignore: avoid_print
          print('controller helperStatus: ${controller.helperStatus}');
          // ignore: avoid_print
          print('helper live status: ${await controller.helper.status()}');
        }
        expect(rule.exitCode, 0, reason: rule.stderr.toString());

        final blockedCurl = await Process.run('curl.exe', [
          '-sS',
          '--max-time',
          '5',
          '-o',
          'NUL',
          '-w',
          '%{http_code}',
          'https://example.com',
        ]);
        expect(blockedCurl.stdout.toString().trim(), isNot('200'));

        // The loopback helper API must remain reachable while outbound is blocked.
        final blockedStatus = await controller.helper.status();
        expect(blockedStatus.state, 'blocked');

        await controller.releaseKillSwitchBlock();
        expect(controller.killSwitchTripped, isFalse);
        final checkRemoved = await Process.run('netsh', [
          'advfirewall',
          'firewall',
          'show',
          'rule',
          'name=MyNetKillSwitch',
        ]);
        expect(checkRemoved.exitCode, isNot(0));
        final restoredCurl = await Process.run('curl.exe', [
          '-sS',
          '--max-time',
          '15',
          '-o',
          'NUL',
          '-w',
          '%{http_code}',
          'https://example.com',
        ]);
        expect(restoredCurl.stdout.toString().trim(), '200');
      } finally {
        try {
          await controller.releaseKillSwitchBlock();
        } catch (_) {}
        try {
          await controller.helper.stopIfRunning();
        } catch (_) {}
        await Process.run('netsh', [
          'advfirewall',
          'firewall',
          'delete',
          'rule',
          'name=MyNetKillSwitch',
        ]);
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
