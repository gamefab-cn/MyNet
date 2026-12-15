import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';

import '../../app_controller.dart';
import '../theme.dart';
import '../widgets.dart';

class SubscriptionsPage extends StatelessWidget {
  final AppController controller;

  const SubscriptionsPage({super.key, required this.controller});

  Future<void> _addSubscription(BuildContext context) async {
    final result = await showDialog<_AddSubscriptionResult>(
      context: context,
      builder: (_) => _AddSubscriptionDialog(controller: controller),
    );
    if (!context.mounted || result == null) return;
    if (result.updated) {
      showAppSnack(context, '订阅已添加并完成首次更新');
    } else {
      final latest = controller.subscriptions.isEmpty
          ? null
          : controller.subscriptions.last;
      showAppSnack(
        context,
        '订阅已添加，但首次更新失败：${latest?.lastError ?? '未知错误'}',
        error: true,
      );
    }
  }

  Future<void> _update(BuildContext context, Subscription sub) async {
    try {
      await controller.updateSubscription(sub.id);
      if (!context.mounted) return;
      showAppSnack(context, '订阅已更新');
    } catch (e) {
      if (!context.mounted) return;
      showAppSnack(context, '更新失败：$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final hPad = compact ? 16.0 : 28.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(hPad, compact ? 16 : 24, hPad, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeader(
                title: '订阅',
                subtitle:
                    '支持 Base64 分享链接与 Clash YAML 订阅 · '
                    '${controller.subscriptions.length} 个订阅',
                trailing: FilledButton.icon(
                  onPressed: controller.busy
                      ? null
                      : () => _addSubscription(context),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('添加订阅'),
                ),
              ),
              const SizedBox(height: 16),
              const InfoBanner(
                icon: Icons.info_outline_rounded,
                message:
                    '订阅会自动识别 Base64 分享链接集合与 Clash YAML。'
                    'Clash YAML 目前只导入 proxies 节点，不导入 proxy-groups、rules 或远程 proxy-providers。'
                    '更新失败时会保留上一份可用节点。',
                color: MyNetColors.cyan,
              ),
              const SizedBox(height: 16),
              Expanded(
                child: controller.subscriptions.isEmpty
                    ? EmptyState(
                        icon: Icons.cloud_download_outlined,
                        title: '还没有订阅',
                        message:
                            '添加服务商提供的订阅地址，云梭会解析 Base64 分享链接或 Clash YAML 中的节点。\n'
                            '订阅地址中包含访问令牌，请只添加信任的来源。',
                        action: FilledButton.icon(
                          onPressed: controller.busy
                              ? null
                              : () => _addSubscription(context),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('添加第一个订阅'),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 28),
                        itemCount: controller.subscriptions.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final sub = controller.subscriptions[index];
                          return _SubscriptionTile(
                            sub: sub,
                            controller: controller,
                            onUpdate: () => _update(context, sub),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SubscriptionTile extends StatelessWidget {
  final Subscription sub;
  final AppController controller;
  final VoidCallback onUpdate;

  const _SubscriptionTile({
    required this.sub,
    required this.controller,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: MyNetColors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.cloud_outlined,
                  color: MyNetColors.accent,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sub.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: MyNetColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      LogRedactor.redactUrl(sub.url),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: MyNetColors.textMuted,
                        fontFamily: 'Consolas',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 58,
                child: Column(
                  children: [
                    Text(
                      '${sub.nodeCount}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: MyNetColors.text,
                      ),
                    ),
                    const Text(
                      '节点',
                      style: TextStyle(
                        fontSize: 11,
                        color: MyNetColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: controller.busy ? '正在更新' : '立即更新',
                onPressed: controller.busy ? null : onUpdate,
                icon: controller.busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
              IconButton(
                tooltip: '删除订阅',
                onPressed: controller.busy
                    ? null
                    : () async {
                        final confirmed = await showConfirmDialog(
                          context,
                          title: '删除订阅',
                          message:
                              '将同时删除“${sub.name}”导入的 ${sub.nodeCount} 个节点，'
                              '此操作不可撤销。',
                          confirmLabel: '删除',
                          destructive: true,
                        );
                        if (confirmed) {
                          await controller.deleteSubscription(sub.id);
                        }
                      },
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: MyNetColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  '上次成功更新：${formatTimestamp(sub.lastSuccessAt)}  ·  '
                  '${sub.autoUpdate ? '每 ${sub.updateIntervalMinutes} 分钟自动更新' : '仅手动更新'}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: MyNetColors.textMuted,
                  ),
                ),
              ),
              SizedBox(
                height: 30,
                child: FittedBox(
                  child: Switch(
                    value: sub.autoUpdate,
                    onChanged: (value) =>
                        controller.toggleSubscriptionAutoUpdate(sub.id, value),
                  ),
                ),
              ),
            ],
          ),
          if (sub.lastError != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: MyNetColors.orange.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: MyNetColors.orange.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                sub.lastError!,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: MyNetColors.orange,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AddSubscriptionResult {
  final bool updated;

  const _AddSubscriptionResult({required this.updated});
}

class _AddSubscriptionDialog extends StatefulWidget {
  final AppController controller;

  const _AddSubscriptionDialog({required this.controller});

  @override
  State<_AddSubscriptionDialog> createState() => _AddSubscriptionDialogState();
}

class _AddSubscriptionDialogState extends State<_AddSubscriptionDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _url = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final url = _url.text.trim();
    if (url.isEmpty) {
      setState(() => _error = '请输入订阅地址');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await widget.controller.addSubscription(
        name: _name.text.trim(),
        url: url,
      );
      if (!mounted) return;
      Navigator.of(context).pop(_AddSubscriptionResult(updated: updated));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加订阅'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: '名称（可选）',
                hintText: '例如：机场 A',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              decoration: const InputDecoration(
                labelText: '订阅地址',
                hintText: 'https://example.com/subscribe?token=...',
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '会用云梭的 User-Agent 下载内容，自动识别 Base64 分享链接或 Clash YAML。',
              style: TextStyle(fontSize: 12, color: MyNetColors.textMuted),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: MyNetColors.red),
              ),
            ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? '正在下载…' : '添加并更新'),
        ),
      ],
    );
  }
}
