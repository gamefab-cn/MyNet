import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';

import '../../app_controller.dart';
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
  late final TextEditingController _updateUrl;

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
    _tunStack = s.tun.stack;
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
    _updateUrl = TextEditingController(text: s.updateManifestUrl);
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
    _updateUrl.dispose();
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

  Future<void> _openDataDir() async {
    try {
      await Process.start('explorer.exe', [
        controller.dataDirPath,
      ], mode: ProcessStartMode.detached);
    } catch (e) {
      if (mounted) showAppSnack(context, '无法打开目录：$e', error: true);
    }
  }

  Future<void> _saveUpdateUrl() async {
    await controller.updateBaseSettings(
      updateManifestUrl: _updateUrl.text.trim(),
    );
    if (!mounted) return;
    showAppSnack(context, '更新清单地址已保存');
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
    final available = controller.availableUpdate;
    if (available == null || controller.updateBusy) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '安装更新 v${available.version}',
      message:
          'MyNet 会断开当前连接并退出，然后启动静默安装程序。'
          '安装包已通过更新清单中的 SHA-256 校验。是否继续？',
      confirmLabel: '下载并安装',
    );
    if (!confirmed || !mounted) return;
    final started = await controller.downloadAndInstallUpdate();
    if (!mounted) return;
    if (started) {
      await widget.onExit();
    } else {
      showAppSnack(context, controller.updateError ?? '更新失败', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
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
                      _toggleRow(
                        title: '关闭窗口时最小化到托盘',
                        subtitle: '关闭后仍保持连接；请从托盘菜单退出 MyNet 以恢复系统代理。',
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
                        subtitle: '仅写入当前用户启动项，不会安装系统服务。',
                        value: controller.settings.launchAtStartup,
                        onChanged: (value) async {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          try {
                            await controller.setLaunchAtStartup(value);
                            if (mounted) setState(() {});
                          } catch (e) {
                            messenger
                              ?..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text('$e'),
                                  backgroundColor: const Color(0xFF3A1820),
                                ),
                              );
                          }
                        },
                      ),
                      const SizedBox(height: 14),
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
                          Expanded(child: CopyableText(controller.dataDirPath)),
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
                      ),
                      const SizedBox(height: 8),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '便携模式：userdata 目录与程序放在一起，全部为明文 JSON。',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: MyNetColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _section(
                  title: '本机代理与日志',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _mixedPort,
                              keyboardType: TextInputType.number,
                              decoration: _decoration('混合代理端口'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _apiPort,
                              keyboardType: TextInputType.number,
                              decoration: _decoration('本地控制 API 端口'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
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
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _bypass,
                        decoration: _decoration(
                          '系统代理绕过列表（ProxyOverride）',
                          hint: '<local>;localhost;127.0.0.1;10.*;192.168.*',
                        ),
                      ),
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
                      const InfoBanner(
                        icon: Icons.admin_panel_settings_outlined,
                        message:
                            'TUN 需要管理员权限：首次启用时弹出 UAC，退出后不安装常驻服务。'
                            'TUN 与系统代理模式互斥，切换模式会自动重新连接。',
                        color: MyNetColors.cyan,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _tunInterface,
                              decoration: _decoration('虚拟网卡名称'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 140,
                            child: TextField(
                              controller: _tunMtu,
                              keyboardType: TextInputType.number,
                              decoration: _decoration('MTU'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 190,
                            child: DropdownButtonFormField<String>(
                              initialValue: _tunStack,
                              decoration: _decoration('协议栈'),
                              dropdownColor: MyNetColors.panelElevated,
                              items: const [
                                DropdownMenuItem(
                                  value: 'system',
                                  child: Text('system'),
                                ),
                                DropdownMenuItem(
                                  value: 'gvisor',
                                  child: Text('gvisor'),
                                ),
                                DropdownMenuItem(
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
                        ],
                      ),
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
                            ? (value) => setState(() => _tunStrictRoute = value)
                            : null,
                      ),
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
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _remoteServer,
                              decoration: _decoration('远程 DoH 服务器 IP/域名'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _remotePort,
                              keyboardType: TextInputType.number,
                              decoration: _decoration('端口'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _remoteServerName,
                              decoration: _decoration('TLS Server Name'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _remotePath,
                              decoration: _decoration('DoH 路径'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _directServer,
                              decoration: _decoration('直连 DNS 服务器'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _directPort,
                              keyboardType: TextInputType.number,
                              decoration: _decoration('端口'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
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
                        ],
                      ),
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
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _fakeIpV4,
                              decoration: _decoration('fake-ip IPv4 段'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _fakeIpV6,
                              decoration: _decoration('fake-ip IPv6 段'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: controller.busy ? null : _saveDns,
                          child: const Text('保存 DNS 设置'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _section(
                  title: '核心与助手',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _infoRow('sing-box', controller.coreVersion ?? '读取中…'),
                      const SizedBox(height: 8),
                      _infoRow('核心路径', controller.corePath),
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
                      const SizedBox(height: 8),
                      _infoRow('核心状态', switch (controller.core.state) {
                        CoreRuntimeState.running => '运行中',
                        CoreRuntimeState.starting => '启动中',
                        CoreRuntimeState.stopping => '停止中',
                        CoreRuntimeState.failed => '失败',
                        CoreRuntimeState.stopped => '已停止',
                      }),
                      if (controller.helperStatus != null) ...[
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
                          const Text(
                            '当前版本',
                            style: TextStyle(
                              fontSize: 12,
                              color: MyNetColors.textMuted,
                            ),
                          ),
                          const SizedBox(width: 12),
                          CopyableText('v$appVersion (build $appBuild)'),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _updateUrl,
                        decoration: _decoration(
                          '更新清单 URL',
                          hint: 'https://example.com/mynet/update.json',
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        '清单 JSON：'
                        '{"version":"0.2.1","url":"https://.../MyNetSetup-0.2.1.exe",'
                        '"sha256":"64位十六进制","notes":"更新说明"}',
                        style: TextStyle(
                          fontSize: 11,
                          color: MyNetColors.textMuted,
                          fontFamily: 'Consolas',
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _toggleRow(
                        title: '自动检查更新',
                        subtitle: '启动后与每 6 小时检查更新清单；不会静默安装，下载与安装由你确认。',
                        value: controller.settings.autoCheckUpdates,
                        onChanged: (value) async {
                          await controller.updateBaseSettings(
                            autoCheckUpdates: value,
                          );
                          if (mounted) setState(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: controller.updateBusy
                                ? null
                                : _saveUpdateUrl,
                            icon: const Icon(Icons.save_outlined, size: 17),
                            label: const Text('保存更新地址'),
                          ),
                          FilledButton.icon(
                            onPressed: controller.updateBusy
                                ? null
                                : _checkUpdates,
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
                              controller.updateBusy ? '处理中…' : '检查更新',
                            ),
                          ),
                        ],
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
                      if (controller.availableUpdate != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: MyNetColors.accent.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: MyNetColors.accent.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '可更新到 v${controller.availableUpdate!.version}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: MyNetColors.text,
                                ),
                              ),
                              if (controller
                                  .availableUpdate!
                                  .notes
                                  .isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  controller.availableUpdate!.notes,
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
                                label: Text(
                                  '下载并安装 v${controller.availableUpdate!.version}',
                                ),
                              ),
                            ],
                          ),
                        ),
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
                    label: const Text('退出 MyNet'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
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
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: MyNetColors.text,
                ),
              ),
              if (trailing != null) ...[const Spacer(), trailing],
            ],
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
