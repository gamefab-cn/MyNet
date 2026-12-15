import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import 'pages/home_page.dart';
import 'pages/nodes_page.dart';
import 'pages/routing_page.dart';
import 'pages/settings_page.dart';
import 'pages/subscriptions_page.dart';
import 'theme.dart';
import 'widgets.dart';

class MyNetShell extends StatefulWidget {
  final AppController controller;
  final Future<void> Function() onExit;

  const MyNetShell({super.key, required this.controller, required this.onExit});

  @override
  State<MyNetShell> createState() => _MyNetShellState();
}

class _MyNetShellState extends State<MyNetShell> {
  int _index = 0;

  static const _items = [
    (Icons.space_dashboard_rounded, '主页'),
    (Icons.dns_rounded, '节点'),
    (Icons.cloud_download_outlined, '订阅'),
    (Icons.alt_route_rounded, '路由'),
    (Icons.tune_rounded, '设置'),
  ];

  void _select(int index) {
    if (_index == index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final pages = <Widget>[
          HomePage(
            controller: controller,
            onOpenNodes: () => _select(1),
            onOpenSubscriptions: () => _select(2),
          ),
          NodesPage(controller: controller),
          SubscriptionsPage(controller: controller),
          RoutingPage(controller: controller),
          SettingsPage(controller: controller, onExit: widget.onExit),
        ];
        final content = DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0B111A), MyNetColors.background],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (controller.error != null && _index != 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: InfoBanner(
                      color: MyNetColors.red,
                      icon: Icons.warning_amber_rounded,
                      message: controller.error!,
                    ),
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _index,
                    sizing: StackFit.expand,
                    children: pages,
                  ),
                ),
              ],
            ),
          ),
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 760;
            if (isNarrow) {
              return Scaffold(
                body: content,
                bottomNavigationBar: NavigationBar(
                  backgroundColor: MyNetColors.sidebar,
                  indicatorColor: MyNetColors.accent.withValues(alpha: 0.2),
                  selectedIndex: _index,
                  onDestinationSelected: _select,
                  destinations: [
                    for (final item in _items)
                      NavigationDestination(
                        icon: Icon(item.$1),
                        label: item.$2,
                      ),
                  ],
                ),
              );
            }
            return Scaffold(
              body: Row(
                children: [
                  _Sidebar(
                    index: _index,
                    items: _items,
                    controller: controller,
                    onSelect: _select,
                  ),
                  Expanded(child: content),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _Sidebar extends StatelessWidget {
  final int index;
  final List<(IconData, String)> items;
  final AppController controller;
  final ValueChanged<int> onSelect;

  const _Sidebar({
    required this.index,
    required this.items,
    required this.controller,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final active = controller.activeProfile;
    return Container(
      width: 226,
      decoration: const BoxDecoration(
        color: MyNetColors.sidebar,
        border: Border(right: BorderSide(color: MyNetColors.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: [
                      BoxShadow(
                        color: MyNetColors.accent.withValues(alpha: 0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Image.asset(
                      'assets/app_icon.png',
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '云梭',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                          color: MyNetColors.text,
                        ),
                      ),
                      Text(
                        'sing-box 核心',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: MyNetColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Divider(height: 1),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++)
            _NavItem(
              icon: items[i].$1,
              label: items[i].$2,
              selected: index == i,
              onTap: () => onSelect(i),
            ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: MyNetColors.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: MyNetColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: controller.busy
                              ? MyNetColors.orange
                              : (controller.connected
                                    ? MyNetColors.green
                                    : MyNetColors.textMuted),
                          boxShadow: controller.connected
                              ? [
                                  BoxShadow(
                                    color: MyNetColors.green.withValues(
                                      alpha: 0.55,
                                    ),
                                    blurRadius: 8,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          controller.statusText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: MyNetColors.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    active?.displayName ?? '未选择节点',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: MyNetColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 34,
                    child: FilledButton(
                      onPressed: controller.busy
                          ? null
                          : controller.killSwitchTripped
                          ? controller.releaseKillSwitchBlock
                          : controller.toggleConnection,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(
                        controller.killSwitchTripped
                            ? '解除阻断'
                            : (controller.connected ? '断开连接' : '连接'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: selected
            ? MyNetColors.accent.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected ? MyNetColors.accent : MyNetColors.textMuted,
                ),
                const SizedBox(width: 11),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? MyNetColors.text : MyNetColors.textMuted,
                  ),
                ),
                if (selected) ...[
                  const Spacer(),
                  Container(
                    width: 4,
                    height: 16,
                    decoration: BoxDecoration(
                      color: MyNetColors.accent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
