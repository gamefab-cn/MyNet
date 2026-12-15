import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';

import '../../app_controller.dart';
import '../../platform/app_platform.dart';
import '../theme.dart';
import '../widgets.dart';

class HomePage extends StatelessWidget {
  final AppController controller;
  final VoidCallback onOpenNodes;
  final VoidCallback onOpenSubscriptions;

  const HomePage({
    super.key,
    required this.controller,
    required this.onOpenNodes,
    required this.onOpenSubscriptions,
  });

  @override
  Widget build(BuildContext context) {
    final active = controller.activeProfile;
    final isAndroid = AppPlatform.isAndroid;
    final modeLabel = controller.connected
        ? (isAndroid
              ? 'Android VPN'
              : (controller.connectedMode == ProxyMode.tun ? 'TUN' : '系统代理'))
        : '未连接';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final hPad = compact ? 16.0 : 28.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(hPad, compact ? 16 : 24, hPad, 30),
          children: [
            PageHeader(
              title: '主页',
              subtitle: isAndroid
                  ? 'Android VPN 客户端 · sing-box 核心'
                  : 'Windows 桌面代理客户端 · sing-box 核心',
              trailing: Pill(
                label: modeLabel,
                color: controller.connected
                    ? MyNetColors.green
                    : MyNetColors.textMuted,
                icon: controller.connected
                    ? Icons.shield_rounded
                    : Icons.shield_outlined,
              ),
            ),
            const SizedBox(height: 18),
            if (!isAndroid && !controller.coreExists)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  color: MyNetColors.red,
                  icon: Icons.error_outline,
                  message:
                      '找不到 sing-box 核心：${controller.corePath}\n'
                      '请将 core\\sing-box.exe、libcronet.dll、wintun.dll 放到程序目录的 core 文件夹。',
                ),
              ),
            if (controller.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  color: MyNetColors.red,
                  icon: Icons.warning_amber_rounded,
                  message: controller.error!,
                ),
              ),
            if (controller.configDirty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  message: '节点、路由或网络设置已修改，重新连接后生效。',
                  action: TextButton(
                    onPressed: controller.busy ? null : controller.reconnect,
                    child: const Text('重新连接'),
                  ),
                ),
              ),
            if (!isAndroid && controller.killSwitchTripped)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  color: MyNetColors.red,
                  icon: Icons.gpp_maybe_outlined,
                  message:
                      controller.error ??
                      'Kill Switch 已阻断外网。重新连接或解除阻断后网络才会恢复。',
                  action: TextButton(
                    onPressed: controller.busy
                        ? null
                        : controller.releaseKillSwitchBlock,
                    child: const Text('解除阻断'),
                  ),
                ),
              ),
            if (!isAndroid &&
                controller.settings.proxyMode == ProxyMode.tun &&
                !controller.helperExists)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: InfoBanner(
                  color: MyNetColors.red,
                  message: '选择 TUN 模式需要程序目录中存在 云梭助手.exe。',
                ),
              ),
            if (compact) ...[
              _ConnectionPanel(controller: controller),
              const SizedBox(height: 14),
              _CurrentNodePanel(
                controller: controller,
                active: active,
                onOpenNodes: onOpenNodes,
              ),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: _ConnectionPanel(controller: controller),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 4,
                    child: _CurrentNodePanel(
                      controller: controller,
                      active: active,
                      onOpenNodes: onOpenNodes,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            if (compact)
              Column(
                children: [
                  _MetricPanel(
                    icon: Icons.lan_outlined,
                    label: '本地混合代理',
                    value: '127.0.0.1:${controller.settings.mixedPort}',
                    hint: 'HTTP / SOCKS5',
                  ),
                  const SizedBox(height: 12),
                  _MetricPanel(
                    icon: Icons.alt_route_rounded,
                    label: '当前路由',
                    value: routingLabel(controller.settings.routingMode),
                    hint: switch (controller.settings.routingMode) {
                      RoutingMode.rule => '按规则分流，未匹配走代理',
                      RoutingMode.global => '全部流量走代理',
                      RoutingMode.direct => '全部直连，核心仅作本机代理',
                    },
                  ),
                  const SizedBox(height: 12),
                  _MetricPanel(
                    icon: Icons.cloud_download_outlined,
                    label: '订阅',
                    value: '${controller.subscriptions.length} 个',
                    hint: '${controller.activeNodeCount} 个可用节点',
                  ),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _MetricPanel(
                      icon: Icons.lan_outlined,
                      label: '本地混合代理',
                      value: '127.0.0.1:${controller.settings.mixedPort}',
                      hint: 'HTTP / SOCKS5',
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _MetricPanel(
                      icon: Icons.alt_route_rounded,
                      label: '当前路由',
                      value: routingLabel(controller.settings.routingMode),
                      hint: switch (controller.settings.routingMode) {
                        RoutingMode.rule => '按规则分流，未匹配走代理',
                        RoutingMode.global => '全部流量走代理',
                        RoutingMode.direct => '全部直连，核心仅作本机代理',
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _MetricPanel(
                      icon: Icons.cloud_download_outlined,
                      label: '订阅',
                      value: '${controller.subscriptions.length} 个',
                      hint: '${controller.activeNodeCount} 个可用节点',
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            Panel(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_open_rounded,
                    size: 18,
                    color: MyNetColors.orange,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      '配置文件完全明文保存在 userdata 目录，其中包含节点密码、UUID 与订阅地址。'
                      '请勿将数据目录或备份文件分享给他人。',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: MyNetColors.textMuted,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (controller.warnings.isNotEmpty) ...[
              const SizedBox(height: 12),
              InfoBanner(
                message: controller.warnings.join('\n'),
                icon: Icons.build_circle_outlined,
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton.icon(
                  onPressed: onOpenNodes,
                  icon: const Icon(Icons.dns_outlined, size: 18),
                  label: const Text('管理节点'),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: onOpenSubscriptions,
                  icon: const Icon(Icons.cloud_outlined, size: 18),
                  label: const Text('管理订阅'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ConnectionPanel extends StatelessWidget {
  final AppController controller;

  const _ConnectionPanel({required this.controller});

  @override
  Widget build(BuildContext context) {
    final connected = controller.connected;
    final busy = controller.busy;
    final accent = connected ? MyNetColors.green : MyNetColors.accent;
    return Panel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: connected
                      ? MyNetColors.green
                      : (busy ? MyNetColors.orange : MyNetColors.textMuted),
                  shape: BoxShape.circle,
                  boxShadow: connected
                      ? [
                          BoxShadow(
                            color: MyNetColors.green.withValues(alpha: 0.6),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                controller.statusText,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: MyNetColors.text,
                ),
              ),
              const Spacer(),
              if (busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [accent, accent.withValues(alpha: 0.55)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.28),
                      blurRadius: 24,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(
                  connected ? Icons.shield_rounded : Icons.power_settings_new,
                  size: 32,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      connected ? '代理已开启' : '代理未开启',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: MyNetColors.text,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      connected
                          ? '流量正通过本地混合端口进入 sing-box。'
                          : '导入节点后点击连接，默认使用规则分流。',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: MyNetColors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : controller.toggleConnection,
                  icon: Icon(
                    connected ? Icons.link_off_rounded : Icons.link_rounded,
                    size: 18,
                  ),
                  label: Text(connected ? '断开连接' : '连接'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                  ),
                ),
              ),
              if (connected) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: busy ? null : controller.reconnect,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('重新连接'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                ),
              ],
            ],
          ),
          if (!AppPlatform.isAndroid) ...[
            const SizedBox(height: 22),
            const Text(
              '代理模式',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: MyNetColors.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<ProxyMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ProxyMode.systemProxy,
                  icon: Icon(Icons.language_rounded, size: 17),
                  label: Text('系统代理'),
                ),
                ButtonSegment(
                  value: ProxyMode.tun,
                  icon: Icon(Icons.shield_outlined, size: 17),
                  label: Text('TUN'),
                ),
              ],
              selected: {controller.settings.proxyMode},
              onSelectionChanged: (selection) {
                if (controller.busy) return;
                final mode = selection.first;
                if (mode != controller.settings.proxyMode) {
                  controller.setProxyMode(mode);
                }
              },
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            '路由模式',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: MyNetColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<RoutingMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: RoutingMode.rule, label: Text('规则')),
              ButtonSegment(value: RoutingMode.global, label: Text('全局')),
              ButtonSegment(value: RoutingMode.direct, label: Text('直连')),
            ],
            selected: {controller.settings.routingMode},
            onSelectionChanged: (selection) {
              if (controller.busy) return;
              final mode = selection.first;
              if (mode != controller.settings.routingMode) {
                controller.setRoutingMode(mode);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _CurrentNodePanel extends StatelessWidget {
  final AppController controller;
  final ProxyProfile? active;
  final VoidCallback onOpenNodes;

  const _CurrentNodePanel({
    required this.controller,
    required this.active,
    required this.onOpenNodes,
  });

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '当前节点',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: MyNetColors.text,
                ),
              ),
              const Spacer(),
              TextButton(onPressed: onOpenNodes, child: const Text('全部节点')),
            ],
          ),
          const SizedBox(height: 14),
          if (controller.profiles.isEmpty)
            EmptyState(
              icon: Icons.dns_outlined,
              title: '还没有节点',
              message: '在“节点”页面粘贴分享链接或 Base64 订阅内容。',
              action: FilledButton(
                onPressed: onOpenNodes,
                child: const Text('去导入节点'),
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: MyNetColors.background.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: MyNetColors.border),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: active?.id,
                  hint: const Text('选择节点'),
                  dropdownColor: MyNetColors.panelElevated,
                  icon: const Icon(Icons.expand_more_rounded),
                  items: controller.profiles
                      .map(
                        (p) => DropdownMenuItem(
                          value: p.id,
                          child: Text(
                            '${p.displayName}  ·  ${protocolLabel(p.protocol)}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: controller.busy
                      ? null
                      : (value) {
                          if (value != null) controller.selectProfile(value);
                        },
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (active != null) ...[
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: protocolColor(active!.protocol)
                          .withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      protocolLabel(active!.protocol),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: protocolColor(active!.protocol),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (active!.tls.enabled)
                    const Pill(
                      label: 'TLS',
                      color: MyNetColors.green,
                      icon: Icons.lock_outline_rounded,
                    ),
                  const SizedBox(width: 6),
                  if (active!.tls.realityEnabled)
                    const Pill(label: 'Reality', color: MyNetColors.cyan),
                ],
              ),
              const SizedBox(height: 14),
              _InfoRow(label: '服务器', value: active!.server),
              const SizedBox(height: 9),
              _InfoRow(label: '端口', value: '${active!.port}'),
              const SizedBox(height: 9),
              _InfoRow(
                label: '传输',
                value: active!.transport.type == 'none'
                    ? 'TLS / 原始 TCP'
                    : active!.transport.type.toUpperCase(),
              ),
              if (active!.tls.serverName.isNotEmpty) ...[
                const SizedBox(height: 9),
                _InfoRow(label: 'SNI', value: active!.tls.serverName),
              ],
            ] else
              const InfoBanner(
                message: '请选择一个节点后再连接。',
                color: MyNetColors.orange,
              ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: MyNetColors.textMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: MyNetColors.text),
          ),
        ),
      ],
    );
  }
}

class _MetricPanel extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String hint;

  const _MetricPanel({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: MyNetColors.accent),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: MyNetColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: MyNetColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: const TextStyle(
              fontSize: 11.5,
              color: MyNetColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
