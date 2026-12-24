import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mynet/app_controller.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;

class _RecordingAppController extends AppController {
  _RecordingAppController({
    required super.dataDirOverride,
    required super.exeDirOverride,
  });

  final List<RoutingMode> connectModes = [];
  int disconnectCount = 0;
  Completer<void>? connectGate;

  @override
  Future<void> connect() async {
    connectModes.add(settings.routingMode);
    final gate = connectGate;
    if (gate != null) {
      debugSetStateForTest(busy: true);
      try {
        await gate.future;
        debugSetStateForTest(connected: true);
      } finally {
        debugSetStateForTest(busy: false, drainPending: true);
      }
      return;
    }
    debugSetStateForTest(connected: true);
  }

  @override
  Future<void> disconnect() async {
    disconnectCount++;
    debugSetStateForTest(connected: false);
  }
}

ProxyProfile _sampleProfile({bool enabled = true}) {
  return ProxyProfile(
    id: 'node-1',
    name: 'Test Node',
    protocol: ProxyProtocol.vless,
    server: 'example.com',
    port: 443,
    enabled: enabled,
    uuid: '11111111-1111-1111-1111-111111111111',
    tls: ProfileTls(enabled: true, serverName: 'example.com'),
  );
}

void _prepareWorkspace(
  Directory dir, {
  required bool launchAtStartup,
  List<ProxyProfile> profiles = const [],
  String? activeProfileId,
  bool createCore = true,
  RoutingMode routingMode = RoutingMode.rule,
}) {
  final store = ConfigStore(dir)..ensureDefaults();
  store.saveProfiles(profiles);
  store.saveSettings(
    AppSettings(
      launchAtStartup: launchAtStartup,
      activeProfileId: activeProfileId,
      routingMode: routingMode,
      autoCheckUpdates: false,
    ),
  );
  if (createCore) {
    File(p.join(dir.path, 'core', 'sing-box.exe'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('stub');
  }
}

void main() {
  test(
    'auto-connects once at startup when launchAtStartup is enabled and an active enabled profile exists',
    () async {
      final temp = Directory.systemTemp.createTempSync('mynet_ctrl_startup_');
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      _prepareWorkspace(
        temp,
        launchAtStartup: true,
        profiles: [_sampleProfile()],
        activeProfileId: 'node-1',
      );

      final controller = _RecordingAppController(
        dataDirOverride: temp.path,
        exeDirOverride: temp.path,
      );
      addTearDown(controller.shutdown);

      await controller.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(controller.connectModes, [RoutingMode.rule]);
    },
  );

  test(
    'does not auto-connect at startup when launchAtStartup is disabled or no enabled node is active',
    () async {
      final disabledTemp = Directory.systemTemp.createTempSync(
        'mynet_ctrl_no_startup_',
      );
      final noNodeTemp = Directory.systemTemp.createTempSync(
        'mynet_ctrl_no_node_',
      );
      addTearDown(() {
        for (final dir in [disabledTemp, noNodeTemp]) {
          try {
            dir.deleteSync(recursive: true);
          } catch (_) {}
        }
      });

      _prepareWorkspace(
        disabledTemp,
        launchAtStartup: false,
        profiles: [_sampleProfile()],
        activeProfileId: 'node-1',
      );
      final offController = _RecordingAppController(
        dataDirOverride: disabledTemp.path,
        exeDirOverride: disabledTemp.path,
      );
      addTearDown(offController.shutdown);
      await offController.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(offController.connectModes, isEmpty);

      _prepareWorkspace(
        noNodeTemp,
        launchAtStartup: true,
        profiles: [_sampleProfile(enabled: false)],
        activeProfileId: 'node-1',
      );
      final disabledNodeController = _RecordingAppController(
        dataDirOverride: noNodeTemp.path,
        exeDirOverride: noNodeTemp.path,
      );
      addTearDown(disabledNodeController.shutdown);
      await disabledNodeController.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(disabledNodeController.connectModes, isEmpty);
    },
  );

  test(
    'does not auto-connect at startup when routingMode is direct',
    () async {
      final temp = Directory.systemTemp.createTempSync('mynet_ctrl_direct_');
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      _prepareWorkspace(
        temp,
        launchAtStartup: true,
        profiles: [_sampleProfile()],
        activeProfileId: 'node-1',
        routingMode: RoutingMode.direct,
      );

      final controller = _RecordingAppController(
        dataDirOverride: temp.path,
        exeDirOverride: temp.path,
      );
      addTearDown(controller.shutdown);

      await controller.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(controller.connectModes, isEmpty);
    },
  );

  test(
    'switchRoutingModeByHotkey reconnects when connected (including same mode and queued while busy)',
    () async {
      final temp = Directory.systemTemp.createTempSync('mynet_ctrl_hotkey_');
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      _prepareWorkspace(
        temp,
        launchAtStartup: false,
        profiles: [_sampleProfile()],
        activeProfileId: 'node-1',
        routingMode: RoutingMode.rule,
      );

      final controller = _RecordingAppController(
        dataDirOverride: temp.path,
        exeDirOverride: temp.path,
      );
      addTearDown(controller.shutdown);
      await controller.initialize();
      controller.debugSetStateForTest(connected: true);

      await controller.switchRoutingModeByHotkey(RoutingMode.global);
      expect(controller.settings.routingMode, RoutingMode.global);
      expect(controller.connectModes, [RoutingMode.global]);

      // Pressing the same mode hotkey forces a reconnect.
      await controller.switchRoutingModeByHotkey(RoutingMode.global);
      expect(controller.connectModes, [RoutingMode.global, RoutingMode.global]);

      // Pressing another mode hotkey while busy queues and runs after busy ends.
      final gate = Completer<void>();
      controller.connectGate = gate;
      final firstConnect = controller.switchRoutingModeByHotkey(
        RoutingMode.rule,
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.busy, isTrue);

      await controller.switchRoutingModeByHotkey(RoutingMode.direct);
      controller.connectGate = null;
      gate.complete();
      await firstConnect;
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.settings.routingMode, RoutingMode.direct);
      expect(controller.connectModes, [
        RoutingMode.global,
        RoutingMode.global,
        RoutingMode.rule,
        RoutingMode.direct,
      ]);
    },
  );

  test(
    'switchRoutingModeByHotkey connects when disconnected if an enabled profile is ready',
    () async {
      final temp = Directory.systemTemp.createTempSync(
        'mynet_ctrl_hotkey_off_',
      );
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      _prepareWorkspace(
        temp,
        launchAtStartup: false,
        profiles: [_sampleProfile()],
        activeProfileId: 'node-1',
        routingMode: RoutingMode.rule,
      );

      final controller = _RecordingAppController(
        dataDirOverride: temp.path,
        exeDirOverride: temp.path,
      );
      addTearDown(controller.shutdown);
      await controller.initialize();

      await controller.switchRoutingModeByHotkey(RoutingMode.global);
      expect(controller.settings.routingMode, RoutingMode.global);
      expect(controller.connectModes, [RoutingMode.global]);
      expect(controller.connected, isTrue);
    },
  );

  test(
    'toggleConnectionByHotkey connects when disconnected and disconnects when connected',
    () async {
      final temp = Directory.systemTemp.createTempSync(
        'mynet_ctrl_toggle_hk_',
      );
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      _prepareWorkspace(
        temp,
        launchAtStartup: false,
        profiles: [_sampleProfile()],
        activeProfileId: 'node-1',
        routingMode: RoutingMode.rule,
      );

      final controller = _RecordingAppController(
        dataDirOverride: temp.path,
        exeDirOverride: temp.path,
      );
      addTearDown(controller.shutdown);
      await controller.initialize();

      expect(controller.connected, isFalse);
      await controller.toggleConnectionByHotkey();
      expect(controller.connectModes, [RoutingMode.rule]);
      expect(controller.connected, isTrue);

      await controller.toggleConnectionByHotkey();
      expect(controller.disconnectCount, 1);
      expect(controller.connected, isFalse);
    },
  );

  test(
    'addRule inserts custom rules above default ruleSets and auto-reconnects when connected in rule mode',
    () async {
      final temp = Directory.systemTemp.createTempSync('mynet_ctrl_rules_');
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      _prepareWorkspace(
        temp,
        launchAtStartup: false,
        profiles: [_sampleProfile()],
        activeProfileId: 'node-1',
        routingMode: RoutingMode.rule,
      );

      final controller = _RecordingAppController(
        dataDirOverride: temp.path,
        exeDirOverride: temp.path,
      );
      addTearDown(controller.shutdown);
      await controller.initialize();
      controller.debugSetStateForTest(connected: true);

      // Default workspace starts with 2 ruleSet rules.
      expect(controller.routing.rules, hasLength(2));
      expect(controller.routing.rules.first.kind, RuleKind.ruleSet);

      controller.addRule(
        RuleKind.domainSuffix,
        'custom.example',
        RouteAction.direct,
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.routing.rules, hasLength(3));
      expect(controller.routing.rules.first.kind, RuleKind.domainSuffix);
      expect(controller.routing.rules.first.value, 'custom.example');
      expect(controller.connectModes, [RoutingMode.rule]);

      final customId = controller.routing.rules.first.id;
      controller.updateRuleEnabled(customId, false);
      await Future<void>.delayed(Duration.zero);
      expect(controller.connectModes, [RoutingMode.rule, RoutingMode.rule]);

      controller.deleteRule(customId);
      await Future<void>.delayed(Duration.zero);
      expect(controller.routing.rules, hasLength(2));
      expect(controller.connectModes, [
        RoutingMode.rule,
        RoutingMode.rule,
        RoutingMode.rule,
      ]);
    },
  );
}
