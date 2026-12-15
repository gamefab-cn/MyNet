import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mynet/app_controller.dart';
import 'package:mynet/ui/shell.dart';
import 'package:mynet/ui/theme.dart';

void main() {
  testWidgets('shell renders and imports a node and a routing rule', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp = Directory.systemTemp.createTempSync('mynet_ui_test_');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final controller = AppController(
      dataDirOverride: temp.path,
      exeDirOverride: temp.path,
    );
    await tester.runAsync(controller.initialize);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMyNetTheme(),
        home: MyNetShell(controller: controller, onExit: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('主页'), findsWidgets);
    expect(find.text('代理未开启'), findsOneWidget);

    await tester.tap(find.text('节点'));
    await tester.pumpAndSettle();
    expect(find.text('还没有节点'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '导入节点'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'vless://11111111-1111-1111-1111-111111111111@example.com:443'
      '?security=tls&sni=example.com#Test%20Node',
    );
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await tester.pumpAndSettle();
    expect(controller.profiles, hasLength(1));
    expect(controller.profiles.single.name, 'Test Node');
    expect(find.text('Test Node'), findsWidgets);

    await tester.tap(find.text('路由'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '添加规则'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'example.org');
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    expect(controller.routing.rules, hasLength(1));
    expect(find.text('example.org'), findsOneWidget);

    await tester.tap(find.text('订阅'));
    await tester.pumpAndSettle();
    expect(find.text('还没有订阅'), findsOneWidget);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('关闭窗口时最小化到托盘'), findsOneWidget);
    expect(find.text('TUN'), findsWidgets);

    await tester.runAsync(controller.shutdown);
  });
}
