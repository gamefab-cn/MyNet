import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';

import '../../app_controller.dart';
import '../../platform/android_vpn_bridge.dart';
import '../../platform/app_platform.dart';
import '../../version.dart';
import '../theme.dart';
import '../widgets.dart';

class SettingsPage extends StatefulWidget {
  final AppController controller;
  final Future<void> Function() onExit;

  const SettingsPage({
    super.key,
    required this.controller,
    required this.onExit,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _mixedPort;
  late final TextEditingController _apiPort;
  late final TextEditingController _bypass;
  late String _logLevel;
  late final TextEditingController _tunInterface;
  late final TextEditingController _tunMtu;
  late String _tunStack;
  late bool _tunAutoRoute;
  late bool _tunStrictRoute;
  late final TextEditingController _remoteServer;
  late final TextEditingController _remotePort;
  late final TextEditingController _remoteServerName;
  late final TextEditingController _remotePath;
  late final TextEditingController _directServer;
  late final TextEditingController _directPort;
  late String _dnsStrategy;
  late bool _fakeIpEnabled;
  late final TextEditingController _fakeIpV4;
  late final TextEditingController _fakeIpV6;
  late RoutingHotkeys _draftHotkeys;
  HotkeyAction? _recordingAction;
  bool _flushingDns = false;
  final Map<HotkeyAction, FocusNode> _hotkeyFocusNodes = {
    for (final action in HotkeyAction.values) action: FocusNode(),
  };

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    final s = controller.settings;
    _mixedPort = TextEditingController(text: '${s.mixedPort}');
    _apiPort = TextEditingController(text: '${s.apiPort}');
    _bypass = TextEditingController(text: s.systemProxyBypass);
    _logLevel = s.logLevel;
    _tunInterface = TextEditingController(text: s.tun.interfaceName);
    _tunMtu = TextEditingController(text: '${s.tun.mtu}');
    _tunStack = AppPlatform.isAndroid && s.tun.stack == 'system'
        ? 'gvisor'
        : s.tun.stack;
    _tunAutoRoute = s.tun.autoRoute;
    _tunStrictRoute = s.tun.strictRoute;
    final d = controller.dns;
    _remoteServer = TextEditingController(text: d.remoteServer);
    _remotePort = TextEditingController(text: '${d.remotePort}');
    _remoteServerName = TextEditingController(text: d.remoteServerName);
    _remotePath = TextEditingController(text: d.remotePath);
    _directServer = TextEditingController(text: d.directServer);
    _directPort = TextEditingController(text: '${d.directPort}');
    _dnsStrategy = d.strategy;
    _fakeIpEnabled = d.fakeIpEnabled;
    _fakeIpV4 = TextEditingController(text: d.fakeIpRangeV4);
    _fakeIpV6 = TextEditingController(text: d.fakeIpRangeV6);
    _draftHotkeys = s.routingHotkeys.copy();
  }

  @override
  void dispose() {
    _mixedPort.dispose();
    _apiPort.dispose();
    _bypass.dispose();
    _tunInterface.dispose();
    _tunMtu.dispose();
    _remoteServer.dispose();
    _remotePort.dispose();
    _remoteServerName.dispose();
    _remotePath.dispose();
    _directServer.dispose();
    _directPort.dispose();
    _fakeIpV4.dispose();
    _fakeIpV6.dispose();
    for (final node in _hotkeyFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  InputDecoration _decoration(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: MyNetColors.background.withValues(alpha: 0.45),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: MyNetColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: MyNetColors.border),
      ),
    );
  }

  Future<void> _saveNetwork() async {
    final mixed = int.tryParse(_mixedPort.text.trim());
    final api = int.tryParse(_apiPort.text.trim());
    if (mixed == null || mixed < 1 || mixed > 65535) {
      showAppSnack(context, '本地混合代理端口必须是 1–65535', error: true);
      return;
    }
    if (api == null || api < 1 || api > 65535) {
      showAppSnack(context, '本地控制端口必须是 1–65535', error: true);
      return;
    }
    await controller.updateBaseSettings(
      mixedPort: mixed,
      apiPort: api,
      logLevel: _logLevel,
      systemProxyBypass: _bypass.text.trim(),
    );
    if (!mounted) return;
    showAppSnack(context, '网络设置已保存，重新连接后生效');
  }

  Future<void> _saveTun() async {
    final mtu = int.tryParse(_tunMtu.text.trim());
    final name = _tunInterface.text.trim();
    if (name.isEmpty || name.contains(RegExp(r'[\\/:*?"<>|]'))) {
      showAppSnack(context, 'TUN 网卡名称不能为空或包含非法字符', error: true);
      return;
    }
    if (mtu == null || mtu < 1280 || mtu > 9000) {
      showAppSnack(context, 'MTU 必须在 1280–9000 之间', error: true);
      return;
    }
    await controller.updateTunSettings(
      TunSettings(
        interfaceName: name,
        mtu: mtu,
        stack: _tunStack,
        autoRoute: _tunAutoRoute,
        strictRoute: _tunStrictRoute,
      ),
    );
    if (!mounted) return;
    showAppSnack(context, 'TUN 设置已保存，重新连接后生效');
  }

  Future<void> _saveDns() async {
    final remotePort = int.tryParse(_remotePort.text.trim());
    final directPort = int.tryParse(_directPort.text.trim());
    if (_remoteServer.text.trim().isEmpty ||
        _remoteServerName.text.trim().isEmpty ||
        _directServer.text.trim().isEmpty) {
      showAppSnack(context, 'DNS 服务器地址不能为空', error: true);
      return;
    }
    if (remotePort == null ||
        remotePort < 1 ||
        remotePort > 65535 ||
        directPort == null ||
        directPort < 1 ||
        directPort > 65535) {
      showAppSnack(context, 'DNS 端口必须在 1–65535 之间', error: true);
      return;
    }
    await controller.updateDnsConfig(
      DnsConfig(
        remoteServer: _remoteServer.text.trim(),
        remotePort: remotePort,
        remoteServerName: _remoteServerName.text.trim(),
        remotePath: _remotePath.text.trim().isEmpty
            ? '/dns-query'
            : _remotePath.text.trim(),
        directServer: _directServer.text.trim(),
        directPort: directPort,
        strategy: _dnsStrategy,
        fakeIpEnabled: _fakeIpEnabled,
        fakeIpRangeV4: _fakeIpV4.text.trim().isEmpty
            ? '198.18.0.0/15'
            : _fakeIpV4.text.trim(),
        fakeIpRangeV6: _fakeIpV6.text.trim().isEmpty
            ? 'fc00::/18'
            : _fakeIpV6.text.trim(),
      ),
    );
    if (!mounted) return;
    showAppSnack(context, 'DNS 设置已保存，重新连接后生效');
  }

  Future<void> _flushDns() async {
    if (_flushingDns) return;
    setState(() => _flushingDns = true);
    try {
      final message = await controller.flushDns();
      if (!mounted) return;
      showAppSnack(context, message);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _flushingDns = false);
    }
  }

  Future<void> _openDataDir() async {
    try {
      await Process.start('explorer.exe', [
        controller.dataDirPath,
      ], mode: ProcessStartMode.detached);
    } catch (e) {
      if (mounted) showAppSnack(context, '无法打开目录：$e', error: true);
    }
  }

  Future<void> _saveHotkeys() async {
    final normalized = RoutingHotkeys();
    final seen = <String>{};
    for (final action in HotkeyAction.values) {
      final raw = _draftHotkeys.forAction(action).trim();
      if (raw.isEmpty) {
        _setDraftHotkey(action, '');
        switch (action) {
          case HotkeyAction.toggleConnection:
            normalized.toggleConnection = '';
          case HotkeyAction.rule:
            normalized.rule = '';
          case HotkeyAction.global:
            normalized.global = '';
          case HotkeyAction.direct:
            normalized.direct = '';
        }
        continue;
      }
      final spec = HotkeySpec.tryParse(raw);
      if (spec == null) {
        showAppSnack(
          context,
          '${_hotkeyActionLabel(action)}快捷键无效：$raw',
          error: true,
        );
        return;
      }
      if (!seen.add(spec.displayLabel)) {
        showAppSnack(
          context,
          '快捷键 ${spec.displayLabel} 重复，请为不同操作设置不同的组合键',
          error: true,
        );
        return;
      }
      switch (action) {
        case HotkeyAction.toggleConnection:
          normalized.toggleConnection = spec.displayLabel;
        case HotkeyAction.rule:
          normalized.rule = spec.displayLabel;
        case HotkeyAction.global:
          normalized.global = spec.displayLabel;
        case HotkeyAction.direct:
          normalized.direct = spec.displayLabel;
      }
    }
    _draftHotkeys = normalized.copy();
    final failed = await controller.updateRoutingHotkeys(normalized);
    if (!mounted) return;
    if (failed.isNotEmpty) {
      final names = failed.map(_hotkeyActionLabel).join('、');
      showAppSnack(
        context,
        '已保存，但 $names 快捷键注册失败（可能被其他程序占用）',
        error: true,
      );
    } else {
      showAppSnack(context, '全局快捷键已保存并生效');
    }
    setState(() {});
  }

  void _setDraftHotkey(HotkeyAction action, String value) {
    switch (action) {
      case HotkeyAction.toggleConnection:
        _draftHotkeys.toggleConnection = value;
      case HotkeyAction.rule:
        _draftHotkeys.rule = value;
      case HotkeyAction.global:
        _draftHotkeys.global = value;
      case HotkeyAction.direct:
        _draftHotkeys.direct = value;
    }
  }

  static String _hotkeyActionLabel(HotkeyAction action) {
    return switch (action) {
      HotkeyAction.toggleConnection => '连接 / 断开',
      HotkeyAction.rule => '规则模式',
      HotkeyAction.global => '全局模式',
      HotkeyAction.direct => '直连模式',
    };
  }

  void _resetDefaultHotkeys() {
    setState(() {
      _recordingAction = null;
      _draftHotkeys = RoutingHotkeys();
    });
  }

  KeyEventResult _handleHotkeyKeyEvent(HotkeyAction action, KeyEvent event) {
    if (_recordingAction != action) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;

    final logical = event.logicalKey;
    if (logical == LogicalKeyboardKey.escape) {
      setState(() => _recordingAction = null);
      return KeyEventResult.handled;
    }

    if (_isModifierKey(logical)) {
      return KeyEventResult.handled;
    }

    final keyName = _logicalKeyName(logical);
    if (keyName == null) {
      showAppSnack(context, '不支持该按键，请使用字母、数字、F1–F12 或常用功能键', error: true);
      return KeyEventResult.handled;
    }

    final hw = HardwareKeyboard.instance;
    final formatted = HotkeySpec.format(
      ctrl: hw.isControlPressed,
      alt: hw.isAltPressed,
      shift: hw.isShiftPressed,
      meta: hw.isMetaPressed,
      key: keyName,
    );
    if (formatted.isEmpty) {
      showAppSnack(
        context,
        '请配合 Ctrl / Alt / Shift / Win 中的至少一个修饰键',
        error: true,
      );
      return KeyEventResult.handled;
    }

    setState(() {
      _setDraftHotkey(action, formatted);
      _recordingAction = null;
    });
    return KeyEventResult.handled;
  }

  static bool _isModifierKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.control ||
        key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.alt ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.shift ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.meta ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight ||
        key == LogicalKeyboardKey.capsLock ||
        key == LogicalKeyboardKey.numLock ||
        key == LogicalKeyboardKey.scrollLock;
  }

  static String? _logicalKeyName(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return 'Enter';
    }
    if (key == LogicalKeyboardKey.backspace) return 'Backspace';
    if (key == LogicalKeyboardKey.insert) return 'Insert';
    if (key == LogicalKeyboardKey.delete) return 'Delete';
    if (key == LogicalKeyboardKey.home) return 'Home';
    if (key == LogicalKeyboardKey.end) return 'End';
    if (key == LogicalKeyboardKey.pageUp) return 'PageUp';
    if (key == LogicalKeyboardKey.pageDown) return 'PageDown';
    if (key == LogicalKeyboardKey.arrowUp) return 'Up';
    if (key == LogicalKeyboardKey.arrowDown) return 'Down';
    if (key == LogicalKeyboardKey.arrowLeft) return 'Left';
    if (key == LogicalKeyboardKey.arrowRight) return 'Right';
    if (key == LogicalKeyboardKey.numpad0) return '0';
    if (key == LogicalKeyboardKey.numpad1) return '1';
    if (key == LogicalKeyboardKey.numpad2) return '2';
    if (key == LogicalKeyboardKey.numpad3) return '3';
    if (key == LogicalKeyboardKey.numpad4) return '4';
    if (key == LogicalKeyboardKey.numpad5) return '5';
    if (key == LogicalKeyboardKey.numpad6) return '6';
    if (key == LogicalKeyboardKey.numpad7) return '7';
    if (key == LogicalKeyboardKey.numpad8) return '8';
    if (key == LogicalKeyboardKey.numpad9) return '9';

    final label = key.keyLabel.trim();
    if (label.isNotEmpty && HotkeySpec.tryParse('Ctrl+$label') != null) {
      return label;
    }
    return null;
  }

  Future<void> _checkUpdates() async {
    await controller.checkForUpdates();
    if (!mounted) return;
    final message = controller.updateError ?? controller.updateStatus;
    if (message != null) {
      showAppSnack(context, message, error: controller.updateError != null);
    }
  }

  Future<void> _installUpdate() async {
    final target = controller.selectedRelease ?? controller.availableUpdate;
    if (target == null || controller.updateBusy) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '安装版本 v${target.version}',
      message: AppPlatform.isAndroid
          ? '云梭会从 GitHub（${UpdateService.githubRepo}）下载 v${target.version} APK 并校验 SHA-256，'
                '随后调起系统安装器完成更新。是否继续？'
          : '云梭会从 GitHub（${UpdateService.githubRepo}）下载 v${target.version} 安装包并校验 SHA-256，'
                '随后断开当前连接、退出程序并启动静默安装。是否继续？',
      confirmLabel: '下载并安装',
    );
    if (!confirmed || !mounted) return;
    final started = await controller.downloadAndInstallUpdate(target: target);
    if (!mounted) return;
    if (started) {
      if (AppPlatform.isAndroid) {
        showAppSnack(context, '已拉起系统安装程序');
      } else {
        await widget.onExit();
      }
    } else {
      showAppSnack(context, controller.updateError ?? '更新失败', error: true);
    }
  }

  Future<void> _pickAndroidExcludeApps() async {
    List<InstalledAppInfo> apps;
    try {
      apps = await controller.androidVpn.listInstalledApps();
    } catch (e) {
      if (mounted) {
        showAppSnack(context, '读取应用列表失败：$e', error: true);
      }
      return;
    }
    if (!mounted) return;
    if (apps.isEmpty) {
      showAppSnack(context, '未读取到可绕过的已安装应用');
      return;
    }

    final selected = controller.settings.androidExcludePackages.toSet();
    var query = '';
    final result = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final filtered = apps.where((app) {
              if (query.isEmpty) return true;
              return app.label.toLowerCase().contains(query) ||
                  app.packageName.toLowerCase().contains(query);
            }).toList();
            return AlertDialog(
              backgroundColor: MyNetColors.panelElevated,
              title: Text('分应用绕过 VPN（已选 ${selected.length}）'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 460,
                  maxHeight: 480,
                ),
                child: SizedBox(
                  width: double.maxFinite,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        decoration: _decoration('搜索应用名称或包名'),
                        onChanged: (value) {
                          setDialogState(
                            () => query = value.trim().toLowerCase(),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: filtered.isEmpty
                            ? const Center(
                                child: Text(
                                  '没有匹配的应用',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: MyNetColors.textMuted,
                                  ),
                                ),
                              )
                            : ListView.builder(
                                itemCount: filtered.length,
                                itemBuilder: (context, index) {
                                  final app = filtered[index];
                                  final checked = selected.contains(
                                    app.packageName,
                                  );
                                  return CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    value: checked,
                                    title: Text(
                                      app.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    subtitle: Text(
                                      app.packageName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: MyNetColors.textMuted,
                                      ),
                                    ),
                                    onChanged: (value) {
                                      setDialogState(() {
                                        if (value == true) {
                                          selected.add(app.packageName);
                                        } else {
                                          selected.remove(app.packageName);
                                        }
                                      });
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => setDialogState(() => selected.clear()),
                  child: const Text('清空'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(
                    dialogContext,
                  ).pop(selected.toList()..sort()),
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
      },
    );
    if (result == null || !mounted) return;
    await controller.updateAndroidExcludePackages(result);
    if (!mounted) return;
    setState(() {});
    showAppSnack(context, '分应用设置已保存，重新连接后生效');
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 700;
        final horizontal = compact ? 16.0 : 28.0;
        final top = compact ? 16.0 : 24.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(horizontal, top, horizontal, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PageHeader(title: '设置', subtitle: '网络、TUN、DNS、核心与日志'),
              const SizedBox(height: 16),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    _section(
                      title: '常规',
                      child: Column(
                        children: [
                          if (!AppPlatform.isAndroid) ...[
                            _toggleRow(
                              title: '关闭窗口时最小化到托盘',
                              subtitle: '关闭后仍保持连接；请从托盘菜单退出云梭以恢复系统代理。',
                              value: controller.settings.closeToTray,
                              onChanged: (value) async {
                                await controller.updateBaseSettings(
                                  closeToTray: value,
                                );
                                if (mounted) setState(() {});
                              },
                            ),
                            const SizedBox(height: 6),
                            _toggleRow(
                              title: '登录 Windows 后自动启动',
                              subtitle: '仅写入当前用户启动项，不会安装系统服务；非直连模式且已设置使用中的节点时，启动后将自动连接一次。',
                              value: controller.settings.launchAtStartup,
                              onChanged: (value) async {
                                final messenger = ScaffoldMessenger.maybeOf(
                                  context,
                                );
                                try {
                                  await controller.setLaunchAtStartup(value);
                                  if (mounted) setState(() {});
                                } catch (e) {
                                  messenger
                                    ?..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: Text('$e'),
                                        backgroundColor: const Color(
                                          0xFF3A1820,
                                        ),
                                      ),
                                    );
                                }
                              },
                            ),
                            const SizedBox(height: 14),
                          ],
                          Row(
                            children: [
                              const SizedBox(
                                width: 72,
                                child: Text(
                                  '数据目录',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: MyNetColors.textMuted,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: CopyableText(controller.dataDirPath),
                              ),
                              if (!AppPlatform.isAndroid) ...[
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: _openDataDir,
                                  icon: const Icon(
                                    Icons.folder_open_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('打开'),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              AppPlatform.isAndroid
                                  ? 'Android 应用私有目录：配置以明文 JSON 存储在应用沙盒中。'
                                  : '便携模式：userdata 目录与程序放在一起，全部为明文 JSON。',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: MyNetColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!AppPlatform.isMobile) ...[
                      const SizedBox(height: 14),
                      _section(
                        title: '全局快捷键',
                        trailing: const Text(
                          '全局生效 · 点击输入框后按下组合键设置',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: MyNetColors.textMuted,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final action in HotkeyAction.values) ...[
                              _hotkeyRow(action),
                              if (action != HotkeyAction.direct)
                                const SizedBox(height: 10),
                            ],
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _resetDefaultHotkeys,
                                  icon: const Icon(
                                    Icons.restart_alt_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('恢复默认'),
                                ),
                                FilledButton.icon(
                                  onPressed: _saveHotkeys,
                                  icon: const Icon(
                                    Icons.keyboard_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('保存快捷键'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _section(
                      title: '本机代理与日志',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _responsiveFields(compact, [
                            (
                              flex: 1,
                              width: null,
                              child: TextField(
                                controller: _mixedPort,
                                keyboardType: TextInputType.number,
                                decoration: _decoration('混合代理端口'),
                              ),
                            ),
                            (
                              flex: 1,
                              width: null,
                              child: TextField(
                                controller: _apiPort,
                                keyboardType: TextInputType.number,
                                decoration: _decoration('本地控制 API 端口'),
                              ),
                            ),
                            (
                              flex: 1,
                              width: 150,
                              child: DropdownButtonFormField<String>(
                                initialValue: _logLevel,
                                decoration: _decoration('日志级别'),
                                dropdownColor: MyNetColors.panelElevated,
                                items:
                                    const [
                                          'error',
                                          'warn',
                                          'info',
                                          'debug',
                                          'trace',
                                        ]
                                        .map(
                                          (value) => DropdownMenuItem(
                                            value: value,
                                            child: Text(value),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => _logLevel = value);
                                  }
                                },
                              ),
                            ),
                          ]),
                          if (!AppPlatform.isAndroid) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _bypass,
                              decoration: _decoration(
                                '系统代理绕过列表（ProxyOverride）',
                                hint:
                                    '<local>;localhost;127.0.0.1;10.*;192.168.*',
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton(
                              onPressed: controller.busy ? null : _saveNetwork,
                              child: const Text('保存网络设置'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _section(
                      title: 'TUN',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InfoBanner(
                            icon: Icons.admin_panel_settings_outlined,
                            message: AppPlatform.isAndroid
                                ? 'Android 通过 VpnService 创建本地 TUN 网卡接管设备流量；首次连接需在系统弹窗中授予 VPN 权限。'
                                : 'TUN 需要管理员权限：首次启用时弹出 UAC，退出后不安装常驻服务。'
                                      'TUN 与系统代理模式互斥，切换模式会自动重新连接。',
                            color: MyNetColors.cyan,
                          ),
                          const SizedBox(height: 14),
                          _responsiveFields(compact, [
                            if (!AppPlatform.isAndroid)
                              (
                                flex: 1,
                                width: null,
                                child: TextField(
                                  controller: _tunInterface,
                                  decoration: _decoration('虚拟网卡名称'),
                                ),
                              ),
                            (
                              flex: 1,
                              width: AppPlatform.isAndroid ? null : 140,
                              child: TextField(
                                controller: _tunMtu,
                                keyboardType: TextInputType.number,
                                decoration: _decoration('MTU'),
                              ),
                            ),
                            (
                              flex: 1,
                              width: AppPlatform.isAndroid ? null : 190,
                              child: DropdownButtonFormField<String>(
                                initialValue:
                                    AppPlatform.isAndroid &&
                                        _tunStack == 'system'
                                    ? 'gvisor'
                                    : _tunStack,
                                decoration: _decoration('协议栈'),
                                dropdownColor: MyNetColors.panelElevated,
                                items: [
                                  if (!AppPlatform.isAndroid)
                                    const DropdownMenuItem(
                                      value: 'system',
                                      child: Text('system'),
                                    ),
                                  const DropdownMenuItem(
                                    value: 'gvisor',
                                    child: Text('gvisor'),
                                  ),
                                  const DropdownMenuItem(
                                    value: 'mixed',
                                    child: Text('mixed'),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => _tunStack = value);
                                  }
                                },
                              ),
                            ),
                          ]),
                          const SizedBox(height: 12),
                          _toggleRow(
                            title: '自动路由',
                            subtitle: '由 sing-box 接管系统路由表。',
                            value: _tunAutoRoute,
                            onChanged: (value) {
                              setState(() {
                                _tunAutoRoute = value;
                                if (!value) _tunStrictRoute = false;
                              });
                            },
                          ),
                          _toggleRow(
                            title: '严格路由',
                            subtitle: '增强防泄漏，可能影响局域网发现类应用。',
                            value: _tunStrictRoute,
                            onChanged: _tunAutoRoute
                                ? (value) =>
                                      setState(() => _tunStrictRoute = value)
                                : null,
                          ),
                          if (!AppPlatform.isAndroid)
                            _toggleRow(
                              title: 'Kill Switch（仅 TUN 模式生效）',
                              subtitle:
                                  'TUN 核心异常退出或 UI 失联时，由提权助手添加 Windows 防火墙出站阻断规则，'
                                  '防止流量绕过代理直连；正常断开、退出或重新连接时自动清除。',
                              value: controller.settings.killSwitch,
                              onChanged: (value) async {
                                await controller.updateBaseSettings(
                                  killSwitch: value,
                                );
                                if (mounted) setState(() {});
                              },
                            ),
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton(
                              onPressed: controller.busy ? null : _saveTun,
                              child: const Text('保存 TUN 设置'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (AppPlatform.isAndroid) ...[
                      const SizedBox(height: 14),
                      _section(
                        title: '分应用代理（绕过 VPN）',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              controller
                                      .settings
                                      .androidExcludePackages
                                      .isEmpty
                                  ? '未排除任何应用（全部应用流量走 VPN；云梭自身始终自动绕过）。'
                                  : '已排除 ${controller.settings.androidExcludePackages.length} 个应用直接连接，不经过 VPN 隧道。',
                              style: const TextStyle(
                                fontSize: 12,
                                color: MyNetColors.textMuted,
                                height: 1.4,
                              ),
                            ),
                            if (controller
                                .settings
                                .androidExcludePackages
                                .isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final pkg
                                      in controller
                                          .settings
                                          .androidExcludePackages
                                          .take(8))
                                    Pill(
                                      label: pkg,
                                      color: MyNetColors.accent,
                                    ),
                                  if (controller
                                          .settings
                                          .androidExcludePackages
                                          .length >
                                      8)
                                    Pill(
                                      label:
                                          '+${controller.settings.androidExcludePackages.length - 8}',
                                      color: MyNetColors.textMuted,
                                    ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: controller.busy
                                      ? null
                                      : _pickAndroidExcludeApps,
                                  icon: const Icon(
                                    Icons.apps_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('选择绕过应用'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      controller.androidVpn.openVpnSettings(),
                                  icon: const Icon(
                                    Icons.settings_ethernet_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('系统 VPN 设置'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _section(
                      title: 'DNS',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '远程 DNS 通过当前代理访问，避免 TUN 模式下 DNS 泄漏；'
                            '直连 DNS 用于解析代理服务器地址及直连模式。'
                            'TUN 模式可启用 fake-ip，由核心分配虚拟地址并按域名分流。',
                            style: TextStyle(
                              fontSize: 12,
                              color: MyNetColors.textMuted,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 14),
                          _responsiveFields(compact, [
                            (
                              flex: 3,
                              width: null,
                              child: TextField(
                                controller: _remoteServer,
                                decoration: _decoration('远程 DoH 服务器 IP/域名'),
                              ),
                            ),
                            (
                              flex: 1,
                              width: null,
                              child: TextField(
                                controller: _remotePort,
                                keyboardType: TextInputType.number,
                                decoration: _decoration('端口'),
                              ),
                            ),
                            (
                              flex: 2,
                              width: null,
                              child: TextField(
                                controller: _remoteServerName,
                                decoration: _decoration('TLS Server Name'),
                              ),
                            ),
                            (
                              flex: 2,
                              width: null,
                              child: TextField(
                                controller: _remotePath,
                                decoration: _decoration('DoH 路径'),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 12),
                          _responsiveFields(compact, [
                            (
                              flex: 3,
                              width: null,
                              child: TextField(
                                controller: _directServer,
                                decoration: _decoration('直连 DNS 服务器'),
                              ),
                            ),
                            (
                              flex: 1,
                              width: null,
                              child: TextField(
                                controller: _directPort,
                                keyboardType: TextInputType.number,
                                decoration: _decoration('端口'),
                              ),
                            ),
                            (
                              flex: 1,
                              width: 200,
                              child: DropdownButtonFormField<String>(
                                initialValue: _dnsStrategy,
                                decoration: _decoration('地址策略'),
                                dropdownColor: MyNetColors.panelElevated,
                                items: const [
                                  DropdownMenuItem(
                                    value: 'ipv4_only',
                                    child: Text('仅 IPv4'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'prefer_ipv4',
                                    child: Text('IPv4 优先'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'prefer_ipv6',
                                    child: Text('IPv6 优先'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'ipv6_only',
                                    child: Text('仅 IPv6'),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => _dnsStrategy = value);
                                  }
                                },
                              ),
                            ),
                          ]),
                          const SizedBox(height: 12),
                          _toggleRow(
                            title: 'TUN 模式启用 fake-ip',
                            subtitle:
                                '返回 198.18.0.0/15 等虚拟地址，仅由 sing-box 解析；'
                                'AAAA/HTTPS/SVCB 查询会被拒绝以避免 IPv6 泄漏。',
                            value: _fakeIpEnabled,
                            onChanged: (value) =>
                                setState(() => _fakeIpEnabled = value),
                          ),
                          const SizedBox(height: 10),
                          _responsiveFields(compact, [
                            (
                              flex: 1,
                              width: null,
                              child: TextField(
                                controller: _fakeIpV4,
                                decoration: _decoration('fake-ip IPv4 段'),
                              ),
                            ),
                            (
                              flex: 1,
                              width: null,
                              child: TextField(
                                controller: _fakeIpV6,
                                decoration: _decoration('fake-ip IPv6 段'),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _flushingDns ? null : _flushDns,
                                  icon: Icon(
                                    _flushingDns
                                        ? Icons.hourglass_top_rounded
                                        : Icons.cleaning_services_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    _flushingDns ? '正在刷新…' : '一键刷新 DNS',
                                  ),
                                ),
                                FilledButton(
                                  onPressed: controller.busy ? null : _saveDns,
                                  child: const Text('保存 DNS 设置'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _section(
                      title: AppPlatform.isAndroid ? '核心' : '核心与助手',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _infoRow(
                            'sing-box',
                            controller.coreVersion ??
                                (AppPlatform.isAndroid
                                    ? 'libbox (内置)'
                                    : '读取中…'),
                          ),
                          const SizedBox(height: 8),
                          _infoRow(
                            AppPlatform.isAndroid ? '核心数据目录' : '核心路径',
                            controller.corePath,
                          ),
                          if (!AppPlatform.isAndroid) ...[
                            const SizedBox(height: 8),
                            _infoRow(
                              'mihomo 辅助核心',
                              controller.mihomoExists
                                  ? controller.mihomoPath
                                  : '未找到（SSR / Hysteria v1 不可用）',
                            ),
                            const SizedBox(height: 8),
                            _infoRow(
                              'TUN 助手',
                              controller.helperExists
                                  ? controller.helperPath
                                  : '未找到（TUN 模式不可用）',
                            ),
                          ],
                          const SizedBox(height: 8),
                          _infoRow(
                            AppPlatform.isAndroid ? 'VPN 状态' : '核心状态',
                            AppPlatform.isAndroid
                                ? (controller.connected ? '运行中' : '已停止')
                                : switch (controller.core.state) {
                                    CoreRuntimeState.running => '运行中',
                                    CoreRuntimeState.starting => '启动中',
                                    CoreRuntimeState.stopping => '停止中',
                                    CoreRuntimeState.failed => '失败',
                                    CoreRuntimeState.stopped => '已停止',
                                  },
                          ),
                          if (!AppPlatform.isAndroid &&
                              controller.helperStatus != null) ...[
                            const SizedBox(height: 8),
                            _infoRow(
                              '助手状态',
                              '${controller.helperStatus!.state}'
                                  '${controller.helperStatus!.running ? ' · 核心运行中' : ''}',
                            ),
                          ],
                        ],
                      ),
                    ),
                const SizedBox(height: 14),
                _section(
                  title: '软件更新',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const SizedBox(
                            width: 72,
                            child: Text(
                              '当前版本',
                              style: TextStyle(
                                fontSize: 12,
                                color: MyNetColors.textMuted,
                              ),
                            ),
                          ),
                          Expanded(
                            child: CopyableText('v$appVersion (build $appBuild)'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const SizedBox(
                            width: 72,
                            child: Text(
                              '更新源',
                              style: TextStyle(
                                fontSize: 12,
                                color: MyNetColors.textMuted,
                              ),
                            ),
                          ),
                          const Expanded(
                            child: CopyableText(
                              'GitHub · https://github.com/${UpdateService.githubRepo}/releases',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _toggleRow(
                        title: '自动检查更新',
                        subtitle: '启动后与每 6 小时检查 GitHub 发布版本；不会静默安装，版本选择与安装由你确认。',
                        value: controller.settings.autoCheckUpdates,
                        onChanged: (value) async {
                          await controller.updateBaseSettings(
                            autoCheckUpdates: value,
                          );
                          if (mounted) setState(() {});
                        },
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: controller.updateBusy ? null : _checkUpdates,
                        icon:
                            controller.updateBusy &&
                                controller.updateProgress == null
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded, size: 17),
                        label: Text(
                          controller.updateBusy ? '获取中…' : '获取版本列表 / 检查更新',
                        ),
                      ),
                      if (controller.updateStatus != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          controller.updateStatus!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: MyNetColors.text,
                          ),
                        ),
                      ],
                      if (controller.updateError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          controller.updateError!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: MyNetColors.red,
                          ),
                        ),
                      ],
                      if (controller.updateBusy &&
                          controller.updateProgress != null) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: controller.updateProgress,
                        ),
                      ],
                      if (controller.availableReleases.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          initialValue: controller.selectedRelease?.version,
                          isExpanded: true,
                          dropdownColor: MyNetColors.panelElevated,
                          decoration: _decoration('选择安装版本'),
                          items: [
                            for (var i = 0;
                                i < controller.availableReleases.length;
                                i++)
                              () {
                                final item = controller.availableReleases[i];
                                final isLatest = i == 0;
                                final isCurrent =
                                    UpdateManifest.compareVersions(
                                      item.version,
                                      appVersion,
                                    ) ==
                                    0;
                                final tags = <String>[
                                  if (isLatest) '最新',
                                  if (isCurrent) '当前版本',
                                  if (item.prerelease) '预发布',
                                ];
                                final suffix =
                                    tags.isEmpty ? '' : ' · ${tags.join(' / ')}';
                                return DropdownMenuItem<String>(
                                  value: item.version,
                                  child: Text(
                                    'v${item.version}$suffix',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }(),
                          ],
                          onChanged: controller.updateBusy
                              ? null
                              : (version) {
                                  if (version != null) {
                                    controller.selectReleaseVersion(version);
                                  }
                                },
                        ),
                        if (controller.selectedRelease != null) ...[
                          const SizedBox(height: 10),
                          () {
                            final selected = controller.selectedRelease!;
                            final cmp = UpdateManifest.compareVersions(
                              selected.version,
                              appVersion,
                            );
                            final actionLabel = cmp > 0
                                ? '下载并安装 v${selected.version}'
                                : cmp == 0
                                ? '重新安装 v${selected.version}'
                                : '切换到 v${selected.version}';
                            final sizeMb = selected.sizeBytes != null
                                ? '${(selected.sizeBytes! / (1024 * 1024)).toStringAsFixed(1)} MB'
                                : null;
                            final metaParts = <String>[
                              if (selected.publishedAt.isNotEmpty)
                                '发布于 ${formatTimestamp(selected.publishedAt)}',
                              ?sizeMb,
                            ];
                            return Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: MyNetColors.accent.withValues(
                                  alpha: 0.08,
                                ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: MyNetColors.accent.withValues(
                                    alpha: 0.3,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        '版本 v${selected.version}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: MyNetColors.text,
                                        ),
                                      ),
                                      if (metaParts.isNotEmpty) ...[
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            metaParts.join(' · '),
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: MyNetColors.textMuted,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (selected.notes.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      selected.notes,
                                      maxLines: 6,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: MyNetColors.textMuted,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  FilledButton.icon(
                                    onPressed: controller.updateBusy
                                        ? null
                                        : _installUpdate,
                                    icon: const Icon(
                                      Icons.system_update_alt_rounded,
                                      size: 17,
                                    ),
                                    label: Text(actionLabel),
                                  ),
                                ],
                              ),
                            );
                          }(),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _section(
                  title: '运行日志',
                  trailing: const Text(
                    '显示最近 200 条，敏感字段自动脱敏',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: MyNetColors.textMuted,
                    ),
                  ),
                  child: Container(
                    height: 260,
                    decoration: BoxDecoration(
                      color: MyNetColors.background.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: MyNetColors.border),
                    ),
                    child: controller.logs.isEmpty
                        ? const Center(
                            child: Text(
                              '暂无日志',
                              style: TextStyle(
                                fontSize: 12,
                                color: MyNetColors.textMuted,
                              ),
                            ),
                          )
                        : ListView.builder(
                            reverse: true,
                            padding: const EdgeInsets.all(12),
                            itemCount: controller.logs.length > 200
                                ? 200
                                : controller.logs.length,
                            itemBuilder: (context, index) {
                              final line = controller
                                  .logs[controller.logs.length - 1 - index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: SelectableText(
                                  line,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    height: 1.35,
                                    color: MyNetColors.textMuted,
                                    fontFamily: 'Consolas',
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
                if (!AppPlatform.isAndroid) ...[
                  const SizedBox(height: 20),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => widget.onExit(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: MyNetColors.red,
                        side: BorderSide(
                          color: MyNetColors.red.withValues(alpha: 0.5),
                        ),
                      ),
                      icon: const Icon(
                        Icons.power_settings_new_rounded,
                        size: 17,
                      ),
                      label: const Text('退出 云梭'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
        );
      },
    );
  }

  Widget _responsiveFields(
    bool compact,
    List<({Widget child, int flex, double? width})> items,
  ) {
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            items[i].child,
            if (i + 1 < items.length) const SizedBox(height: 10),
          ],
        ],
      );
    }
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (items[i].width != null)
            SizedBox(width: items[i].width, child: items[i].child)
          else
            Expanded(flex: items[i].flex, child: items[i].child),
          if (i + 1 < items.length) const SizedBox(width: 12),
        ],
      ],
    );
  }

  Widget _hotkeyRow(HotkeyAction action) {
    final isRecording = _recordingAction == action;
    final value = _draftHotkeys.forAction(action);
    final label = _hotkeyActionLabel(action);
    return Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: MyNetColors.text),
          ),
        ),
        Expanded(
          child: Focus(
            focusNode: _hotkeyFocusNodes[action],
            onFocusChange: (focused) {
              if (!focused && _recordingAction == action) {
                setState(() => _recordingAction = null);
              }
            },
            onKeyEvent: (_, event) => _handleHotkeyKeyEvent(action, event),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                setState(() => _recordingAction = action);
                _hotkeyFocusNodes[action]?.requestFocus();
              },
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: MyNetColors.background.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isRecording
                        ? MyNetColors.accent
                        : MyNetColors.border,
                    width: isRecording ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.keyboard_outlined,
                      size: 16,
                      color: isRecording
                          ? MyNetColors.accent
                          : MyNetColors.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isRecording
                            ? '请按下组合键…（Esc 取消）'
                            : (value.isEmpty ? '未设置（点击录入）' : value),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontFamily: isRecording || value.isEmpty
                              ? null
                              : 'Consolas',
                          color: isRecording
                              ? MyNetColors.accent
                              : (value.isEmpty
                                    ? MyNetColors.textMuted
                                    : MyNetColors.text),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: '清空快捷键',
          onPressed: value.isEmpty && !isRecording
              ? null
              : () {
                  setState(() {
                    if (_recordingAction == action) _recordingAction = null;
                    _setDraftHotkey(action, '');
                  });
                },
          icon: const Icon(
            Icons.close_rounded,
            size: 18,
            color: MyNetColors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _section({
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    return Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: MyNetColors.text,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _toggleRow({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontSize: 13, color: MyNetColors.text),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: MyNetColors.textMuted,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: MyNetColors.textMuted),
          ),
        ),
        Expanded(child: CopyableText(value)),
      ],
    );
  }
}
