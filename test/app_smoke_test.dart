import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mynet/app_controller.dart';
import 'package:mynet/ui/pages/settings_page.dart';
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

    await tester.tap(find.byTooltip('分享与二维码'));
    await tester.pumpAndSettle();
    expect(find.text('复制分享链接'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('路由'));
    await tester.pumpAndSettle();
    expect(find.textContaining('全局快捷键：'), findsOneWidget);
    expect(find.text('geosite-geolocation-!cn'), findsOneWidget);
    expect(find.text('geosite-cn'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, '规则集'));
    await tester.pumpAndSettle();
    expect(find.text('规则集镜像源'), findsOneWidget);
    expect(find.text('默认规则集列表'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '添加规则'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'example.org');
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    expect(controller.routing.rules, hasLength(3));
    expect(controller.routing.rules.first.value, 'example.org');
    expect(find.text('example.org'), findsOneWidget);

    await tester.tap(find.text('订阅'));
    await tester.pumpAndSettle();
    expect(find.text('还没有订阅'), findsOneWidget);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('关闭窗口时最小化到托盘'), findsOneWidget);
    expect(find.text('全局快捷键'), findsOneWidget);
    expect(find.text('连接 / 断开'), findsOneWidget);
    final settingsScrollable = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('TUN'),
      300,
      scrollable: settingsScrollable,
    );
    expect(find.text('TUN'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('一键刷新 DNS'),
      300,
      scrollable: settingsScrollable,
    );
    expect(find.text('一键刷新 DNS'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('获取版本列表 / 检查更新'),
      300,
      scrollable: settingsScrollable,
    );
    expect(find.text('获取版本列表 / 检查更新'), findsOneWidget);

    await tester.runAsync(controller.shutdown);
  });

  testWidgets('renders mobile NavigationBar without overflow at 390x844', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp = Directory.systemTemp.createTempSync('mynet_mobile_ui_test_');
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
    expect(find.byType(NavigationBar), findsOneWidget);

    for (final label in const ['节点', '订阅', '路由', '设置', '主页']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('设置'),
      ),
    );
    await tester.pumpAndSettle();

    final settingsScrollable = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('TUN'),
      300,
      scrollable: settingsScrollable,
    );
    expect(find.text('TUN'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('一键刷新 DNS'),
      300,
      scrollable: settingsScrollable,
    );
    expect(find.text('一键刷新 DNS'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('获取版本列表 / 检查更新'),
      300,
      scrollable: settingsScrollable,
    );
    expect(find.text('获取版本列表 / 检查更新'), findsOneWidget);

    await tester.runAsync(controller.shutdown);
  });
}
