import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'app_controller.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

class MyNetApp extends StatefulWidget {
  final AppController controller;
  final WindowsSingleInstance singleInstance;
  final bool startMinimized;

  const MyNetApp({
    super.key,
    required this.controller,
    required this.singleInstance,
    this.startMinimized = false,
  });

  @override
  State<MyNetApp> createState() => _MyNetAppState();
}

class _MyNetAppState extends State<MyNetApp> {
  Window? _window;
  TrayIcon? _tray;
  MenuItem? _connectItem;
  final Map<RoutingMode, MenuItem> _modeItems = {};
  bool _allowClose = false;
  bool _exiting = false;
  bool _desktopReady = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _setupDesktop());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _tray?.dispose();
    super.dispose();
  }

  void _setupDesktop() {
    if (_desktopReady) return;
    _desktopReady = true;
    _window = WindowManager.instance.getCurrent();
    final window = _window;
    if (window != null) {
      window.title = 'MyNet';
      window.minimumSize = const Size(1040, 680).toNative();
      window.setSize(const Size(1200, 780).toNative(), false);
      window.center();
      window.addListener(_onWindowEvent);
      if (widget.startMinimized) {
        window.hide();
      } else {
        window.show();
        window.focus();
      }
    }
    _setupTray();
    _refreshDesktopLabels();
  }

  void _onWindowEvent(WindowEvent event) {
    if (event is WindowCloseRequestedEvent) {
      if (_allowClose) return;
      event.request.cancel();
      if (widget.controller.settings.closeToTray) {
        _window?.hide();
      } else {
        unawaited(_exitApp());
      }
    }
  }

  void _setupTray() {
    final tray = TrayIcon.create();
    if (tray == null) return;
    _tray = tray;
    final icon = ImageAsset.fromAsset('assets/tray_icon.ico');
    if (icon != null) tray.icon = icon;
    tray.setTooltip('MyNet');
    final menu = Menu.create();
    if (menu == null) return;
    final showItem = MenuItem.createWithLabelAndType(
      '显示主窗口',
      MenuItemType.normal,
    );
    showItem?.addListener((event) {
      if (event is MenuItemClickedEvent) _showWindow();
    });
    menu.addItem(showItem);
    menu.addSeparator();

    final connectItem = MenuItem.createWithLabelAndType(
      '连接',
      MenuItemType.normal,
    );
    _connectItem = connectItem;
    connectItem?.addListener((event) {
      if (event is MenuItemClickedEvent && !widget.controller.busy) {
        unawaited(widget.controller.toggleConnection());
      }
    });
    menu.addItem(connectItem);

    for (final entry in const [
      (RoutingMode.rule, '规则模式'),
      (RoutingMode.global, '全局模式'),
      (RoutingMode.direct, '直连模式'),
    ]) {
      final item = MenuItem.createWithLabelAndType(
        entry.$2,
        MenuItemType.checkbox,
      );
      if (item != null) {
        _modeItems[entry.$1] = item;
        item.addListener((event) {
          if (event is MenuItemClickedEvent && !widget.controller.busy) {
            unawaited(widget.controller.setRoutingMode(entry.$1));
          }
        });
        menu.addItem(item);
      }
    }
    menu.addSeparator();
    final exitItem = MenuItem.createWithLabelAndType(
      '退出 MyNet',
      MenuItemType.normal,
    );
    exitItem?.addListener((event) {
      if (event is MenuItemClickedEvent) unawaited(_exitApp());
    });
    menu.addItem(exitItem);

    tray.setContextMenu(menu);
    tray.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
    tray.addListener((event) {
      if (event is TrayIconClickedEvent ||
          event is TrayIconDoubleClickedEvent) {
        _showWindow();
      }
    });
    tray.setVisible(true);
  }

  void _showWindow() {
    _window?.show();
    _window?.focus();
  }

  void _onControllerChanged() {
    _refreshDesktopLabels();
  }

  void _refreshDesktopLabels() {
    final controller = widget.controller;
    _connectItem?.label = controller.busy
        ? '正在处理…'
        : (controller.connected ? '断开连接' : '连接');
    _connectItem?.isEnabled = !controller.busy;
    for (final entry in _modeItems.entries) {
      entry.value
        ..isEnabled = !controller.busy
        ..state = controller.settings.routingMode == entry.key
            ? MenuItemState.checked
            : MenuItemState.unchecked;
    }
    _tray?.setTooltip(controller.connected ? 'MyNet · 已连接' : 'MyNet · 未连接');
    _window?.title = controller.connected ? 'MyNet · 已连接' : 'MyNet';
  }

  Future<void> _exitApp() async {
    if (_exiting) return;
    _exiting = true;
    _allowClose = true;
    try {
      await widget.controller.shutdown();
    } catch (_) {
      // Exit should still proceed.
    }
    try {
      _tray?.dispose();
    } catch (_) {}
    _tray = null;
    widget.singleInstance.release();
    final window = _window;
    if (window != null) {
      window.close();
      Timer(const Duration(seconds: 2), () => exit(0));
    } else {
      exit(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MyNet',
      debugShowCheckedModeBanner: false,
      theme: buildMyNetTheme(),
      home: MyNetShell(controller: widget.controller, onExit: _exitApp),
    );
  }
}
