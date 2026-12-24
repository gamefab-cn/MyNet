import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:tray_manager/tray_manager.dart' hide Image;
import 'package:tray_manager/tray_manager.dart' as tm show Image;
import 'package:window_manager/window_manager.dart';

import 'app_controller.dart';
import 'desktop_hotkeys.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

enum _TrayIconTone { gray, yellow, green }

class MyNetApp extends StatefulWidget {
  final AppController controller;
  final WindowsSingleInstance? singleInstance;
  final bool startMinimized;

  const MyNetApp({
    super.key,
    required this.controller,
    this.singleInstance,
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
  final Map<_TrayIconTone, tm.Image?> _trayIcons = {};
  tm.Image? _fallbackTrayIcon;
  _TrayIconTone? _activeTrayTone;
  final DesktopHotkeys _hotkeys = DesktopHotkeys();
  bool _allowClose = false;
  bool _exiting = false;
  bool _desktopReady = false;
  bool _needsInitialPlacement = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (Platform.isWindows) {
      if (widget.startMinimized) {
        // Keep the Win32 window hidden during autostart and initialize tray +
        // hotkeys immediately without waiting for a visible frame.
        Future.microtask(_setupDesktop);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => _setupDesktop());
      }
    }
  }

  @override
  void dispose() {
    widget.controller.onSyncHotkeys = null;
    _hotkeys.detach();
    widget.controller.removeListener(_onControllerChanged);
    _tray?.dispose();
    super.dispose();
  }

  void _setupDesktop() {
    if (!mounted || _desktopReady) return;
    _desktopReady = true;
    _window = WindowManager.instance.getCurrent();
    final window = _window;
    if (window != null) {
      window.title = '云梭';
      window.minimumSize = const Size(1040, 680).toNative();
      window.addListener(_onWindowEvent);
      if (widget.startMinimized) {
        _needsInitialPlacement = true;
      } else {
        window.setSize(const Size(1200, 780).toNative(), false);
        window.center();
        window.show();
        window.focus();
      }
    }
    _setupTray();
    _setupHotkeys();
    _refreshDesktopLabels();
  }

  void _setupHotkeys() {
    _hotkeys.attach((action) {
      final mode = action.routingMode;
      if (mode != null) {
        unawaited(widget.controller.switchRoutingModeByHotkey(mode));
      } else {
        unawaited(widget.controller.toggleConnectionByHotkey());
      }
    });
    widget.controller.onSyncHotkeys = _hotkeys.apply;
    unawaited(
      _hotkeys.apply(widget.controller.settings.routingHotkeys).then((failed) {
        if (failed.isNotEmpty) {
          final labels = failed
              .map(
                (a) =>
                    '${a.name}(${widget.controller.settings.routingHotkeys.forAction(a)})',
              )
              .join('、');
          debugPrint('部分全局快捷键注册失败：$labels');
        }
      }),
    );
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
    _trayIcons[_TrayIconTone.gray] =
        ImageAsset.fromAsset('assets/tray_icon_gray.ico');
    _trayIcons[_TrayIconTone.yellow] =
        ImageAsset.fromAsset('assets/tray_icon_yellow.ico');
    _trayIcons[_TrayIconTone.green] =
        ImageAsset.fromAsset('assets/tray_icon_green.ico');
    _fallbackTrayIcon = ImageAsset.fromAsset('assets/tray_icon.ico');
    final initialIcon = _trayIcons[_TrayIconTone.gray] ?? _fallbackTrayIcon;
    if (initialIcon != null) tray.icon = initialIcon;
    _activeTrayTone = _TrayIconTone.gray;
    tray.setTooltip('云梭');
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
      '退出 云梭',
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
    final window = _window ??= WindowManager.instance.getCurrent();
    if (window == null) return;
    if (_needsInitialPlacement) {
      _needsInitialPlacement = false;
      window.setSize(const Size(1200, 780).toNative(), false);
      window.center();
    }
    window.show();
    window.focus();
  }

  void _onControllerChanged() {
    if (!Platform.isWindows) return;
    _refreshDesktopLabels();
  }

  static String _formatMenuLabel(String base, String shortcut) {
    final trimmed = shortcut.trim();
    return trimmed.isEmpty ? base : '$base\t$trimmed';
  }

  static String _modeBaseLabel(RoutingMode mode) => switch (mode) {
    RoutingMode.rule => '规则模式',
    RoutingMode.global => '全局模式',
    RoutingMode.direct => '直连模式',
  };

  void _refreshDesktopLabels() {
    final controller = widget.controller;
    final hotkeys = controller.settings.routingHotkeys;
    _connectItem?.label = controller.busy
        ? '正在处理…'
        : _formatMenuLabel(
            controller.connected ? '断开连接' : '连接',
            hotkeys.toggleConnection,
          );
    _connectItem?.isEnabled = !controller.busy;
    for (final entry in _modeItems.entries) {
      entry.value
        ..label = _formatMenuLabel(
          _modeBaseLabel(entry.key),
          hotkeys.forMode(entry.key),
        )
        ..isEnabled = !controller.busy
        ..state = controller.settings.routingMode == entry.key
            ? MenuItemState.checked
            : MenuItemState.unchecked;
    }
    final targetTone = (!controller.connected ||
            controller.settings.routingMode == RoutingMode.direct)
        ? _TrayIconTone.gray
        : (controller.settings.routingMode == RoutingMode.global
              ? _TrayIconTone.green
              : _TrayIconTone.yellow);
    if (targetTone != _activeTrayTone) {
      final nextIcon = _trayIcons[targetTone] ?? _fallbackTrayIcon;
      if (nextIcon != null) {
        _tray?.icon = nextIcon;
      }
      _activeTrayTone = targetTone;
    }
    final modeText = switch (controller.settings.routingMode) {
      RoutingMode.rule => '规则',
      RoutingMode.global => '全局',
      RoutingMode.direct => '直连',
    };
    _tray?.setTooltip(
      controller.connected ? '云梭 · 已连接（$modeText）' : '云梭 · 未连接（$modeText）',
    );
    _window?.title = controller.connected ? '云梭 · 已连接（$modeText）' : '云梭';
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
    if (!Platform.isWindows) return;
    try {
      _tray?.dispose();
    } catch (_) {}
    _tray = null;
    widget.singleInstance?.release();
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
      title: '云梭',
      debugShowCheckedModeBanner: false,
      theme: buildMyNetTheme(),
      home: MyNetShell(controller: widget.controller, onExit: _exitApp),
    );
  }
}
