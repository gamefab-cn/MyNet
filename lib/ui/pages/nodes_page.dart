import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:mynet_core/mynet_core.dart';

import '../../app_controller.dart';
import '../../platform/app_platform.dart';
import '../theme.dart';
import '../widgets.dart';

class NodesPage extends StatefulWidget {
  final AppController controller;

  const NodesPage({super.key, required this.controller});

  @override
  State<NodesPage> createState() => _NodesPageState();
}

class _NodesPageState extends State<NodesPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openImportDialog({String? initialText}) async {
    final result = await showDialog<ShareLinkImportResult>(
      context: context,
      builder: (_) => _ImportDialog(
        controller: widget.controller,
        initialText: initialText ?? '',
      ),
    );
    if (!mounted || result == null) return;
    showAppSnack(
      context,
      '已导入 ${result.profiles.length} 个节点'
      '${result.issues.isEmpty ? '' : '，跳过 ${result.issues.length} 项'}',
    );
    if (result.issues.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('导入报告'),
          content: SizedBox(
            width: 560,
            child: ListView(
              shrinkWrap: true,
              children: result.issues
                  .map(
                    (issue) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        issue.toString(),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: MyNetColors.textMuted,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _importFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      showAppSnack(context, '剪贴板中没有文本', error: true);
      return;
    }
    await _openImportDialog(initialText: text);
  }

  Future<void> _scanQrToImport() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _QrScannerPage()),
    );
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    await _openImportDialog(initialText: scanned.trim());
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final query = _query.trim().toLowerCase();
    final profiles =
        controller.profiles.where((p) {
          if (query.isEmpty) return true;
          return p.name.toLowerCase().contains(query) ||
              p.server.toLowerCase().contains(query) ||
              protocolLabel(p.protocol).toLowerCase().contains(query);
        }).toList()..sort((a, b) {
          final fav = (b.favorite ? 1 : 0).compareTo(a.favorite ? 1 : 0);
          if (fav != 0) return fav;
          return a.createdAt.compareTo(b.createdAt);
        });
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
                title: '节点',
                subtitle: AppPlatform.isAndroid
                    ? '共 ${controller.profiles.length} 个节点 · 支持 VLESS / VMess / SS / Trojan / Hysteria2 / TUIC'
                    : '共 ${controller.profiles.length} 个节点 · '
                          '支持 VLESS / VMess / SS / SSR / Trojan / Hysteria v1 / Hysteria2 / TUIC',
                trailing: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed:
                          controller.busy ||
                              controller.latencyBusy ||
                              controller.profiles.every((p) => !p.enabled)
                          ? null
                          : controller.testAllLatencies,
                      icon: controller.latencyBatchRunning
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.speed_rounded, size: 17),
                      label: Text(
                        controller.latencyBatchRunning
                            ? '测速中…'
                            : (AppPlatform.isAndroid ? '测速当前' : '全部测速'),
                      ),
                    ),
                    if (AppPlatform.isMobile)
                      OutlinedButton.icon(
                        onPressed: _scanQrToImport,
                        icon: const Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 17,
                        ),
                        label: const Text('扫码导入'),
                      ),
                    OutlinedButton.icon(
                      onPressed: _importFromClipboard,
                      icon: const Icon(Icons.content_paste_rounded, size: 17),
                      label: const Text('剪贴板导入'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _openImportDialog(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('导入节点'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: '搜索名称、服务器或协议',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded, size: 17),
                          ),
                    filled: true,
                    fillColor: MyNetColors.panel,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: MyNetColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: MyNetColors.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: profiles.isEmpty
                    ? EmptyState(
                        icon: Icons.dns_outlined,
                        title: controller.profiles.isEmpty
                            ? '还没有节点'
                            : '没有匹配的节点',
                        message: controller.profiles.isEmpty
                            ? '粘贴一条或多条分享链接，或直接粘贴 Base64 编码的订阅内容。\n'
                                  '也可以粘贴 Clash YAML 中的 proxies 列表。'
                            : '尝试更换搜索关键词。',
                        action: controller.profiles.isEmpty
                            ? FilledButton.icon(
                                onPressed: _importFromClipboard,
                                icon: const Icon(
                                  Icons.content_paste_rounded,
                                  size: 17,
                                ),
                                label: const Text('从剪贴板导入'),
                              )
                            : null,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 28),
                        itemCount: profiles.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final profile = profiles[index];
                          return _NodeTile(
                            profile: profile,
                            controller: controller,
                            subscriptionName: _subscriptionName(profile),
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

  String _subscriptionName(ProxyProfile profile) {
    if (profile.subscriptionId == null) return '手动导入';
    for (final sub in widget.controller.subscriptions) {
      if (sub.id == profile.subscriptionId) return sub.name;
    }
    return '订阅';
  }
}

class _NodeTile extends StatelessWidget {
  final ProxyProfile profile;
  final AppController controller;
  final String subscriptionName;

  const _NodeTile({
    required this.profile,
    required this.controller,
    required this.subscriptionName,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = controller.settings.activeProfileId == profile.id;
    final color = protocolColor(profile.protocol);
    final testing = controller.latencyTesting.contains(profile.id);
    final hasLatency = controller.latencyResults.containsKey(profile.id);
    final latency = controller.latencyResults[profile.id];
    final latencyColor = latency == null
        ? MyNetColors.red
        : latency < 300
        ? MyNetColors.green
        : latency < 800
        ? MyNetColors.orange
        : MyNetColors.cyan;
    final desktopOnly =
        AppPlatform.isAndroid &&
        (profile.protocol == ProxyProtocol.ssr ||
            profile.protocol == ProxyProtocol.hysteria1);

    final badge = Container(
      width: 58,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        protocolLabel(profile.protocol),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );

    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              profile.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: MyNetColors.text,
              ),
            ),
            if (isActive) const Pill(label: '当前', color: MyNetColors.green),
            if (!profile.enabled)
              const Pill(label: '已停用', color: MyNetColors.orange),
            if (desktopOnly)
              const Pill(label: '仅桌面端', color: MyNetColors.orange),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '${profile.server}:${profile.port}  ·  $subscriptionName',
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: MyNetColors.textMuted),
        ),
      ],
    );

    final actions = <Widget>[
      if (hasLatency && !testing)
        Pill(
          label: latency == null ? '超时' : '$latency ms',
          color: latencyColor,
        ),
      IconButton(
        tooltip: '分享与二维码',
        onPressed: () {
          showDialog<void>(
            context: context,
            builder: (_) => _ShareNodeDialog(profile: profile),
          );
        },
        icon: const Icon(
          Icons.qr_code_2_rounded,
          size: 20,
          color: MyNetColors.textMuted,
        ),
      ),
      IconButton(
        tooltip: '测试延迟',
        onPressed:
            controller.busy || controller.latencyBusy || !profile.enabled
            ? null
            : () => controller.testLatency(profile.id),
        icon: testing
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(
                Icons.speed_rounded,
                size: 19,
                color: MyNetColors.textMuted,
              ),
      ),
      IconButton(
        tooltip: '收藏',
        onPressed: () => controller.toggleProfileFavorite(profile.id),
        icon: Icon(
          profile.favorite ? Icons.star_rounded : Icons.star_border_rounded,
          color: profile.favorite ? MyNetColors.orange : MyNetColors.textMuted,
        ),
      ),
      if (!isActive)
        TextButton(
          onPressed: controller.busy
              ? null
              : () => controller.selectProfile(profile.id),
          child: const Text('使用'),
        ),
      IconButton(
        tooltip: '删除',
        onPressed: controller.busy
            ? null
            : () async {
                final confirmed = await showConfirmDialog(
                  context,
                  title: '删除节点',
                  message:
                      '确定删除“${profile.displayName}”吗？'
                      '订阅中的节点会在下次更新时重新出现。',
                  confirmLabel: '删除',
                  destructive: true,
                );
                if (confirmed) {
                  await controller.deleteProfile(profile.id);
                }
              },
        icon: const Icon(
          Icons.delete_outline_rounded,
          size: 20,
          color: MyNetColors.textMuted,
        ),
      ),
    ];

    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 560;
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    badge,
                    const SizedBox(width: 12),
                    Expanded(child: infoColumn),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 2,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            );
          }
          return Row(
            children: [
              badge,
              const SizedBox(width: 14),
              Expanded(child: infoColumn),
              ...actions,
            ],
          );
        },
      ),
    );
  }
}

class _ImportDialog extends StatefulWidget {
  final AppController controller;
  final String initialText;

  const _ImportDialog({required this.controller, required this.initialText});

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  late final TextEditingController _text;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final input = _text.text.trim();
    if (input.isEmpty) {
      setState(() => _error = '请粘贴分享链接或 Base64 订阅内容');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.controller.importShareLinks(input);
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '导入失败：$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导入节点'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '粘贴分享链接（vmess / vless / ss / ssr / trojan / hysteria / '
                'hysteria2 / tuic）、Base64 订阅内容，或 Clash YAML 的 proxies 列表。'
                '分享链接支持一行一个。',
                style: TextStyle(fontSize: 12.5, color: MyNetColors.textMuted),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                maxLines: 10,
                minLines: 6,
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'Consolas',
                  color: MyNetColors.text,
                ),
                decoration: InputDecoration(
                  hintText:
                      'vless://...\n整段 Base64 订阅内容\n或 Clash YAML（proxies: ...）',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                  fillColor: MyNetColors.background.withValues(alpha: 0.5),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(fontSize: 12, color: MyNetColors.red),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _fillFromClipboard,
                    icon: const Icon(Icons.content_paste_rounded, size: 16),
                    label: const Text('读取剪贴板'),
                  ),
                  const Text(
                    '内容不会上传到任何服务器，仅保存在本地。',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: MyNetColors.textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: _busy
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check_rounded, size: 17),
          label: Text(_busy ? '导入中…' : '导入'),
        ),
      ],
    );
  }

  Future<void> _fillFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text ?? '';
    if (text.trim().isEmpty) {
      setState(() => _error = '剪贴板中没有文本');
      return;
    }
    _text.text = text;
    setState(() => _error = null);
  }
}

class _ShareNodeDialog extends StatelessWidget {
  final ProxyProfile profile;

  const _ShareNodeDialog({required this.profile});

  @override
  Widget build(BuildContext context) {
    final shareLink = const ShareLinkSerializer().serialize(profile);
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(
              profile.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Pill(
            label: protocolLabel(profile.protocol),
            color: protocolColor(profile.protocol),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '${profile.server}:${profile.port}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: MyNetColors.textMuted,
                  fontFamily: 'Consolas',
                ),
              ),
              const SizedBox(height: 16),
              QrCodeView(data: shareLink, size: 224),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 110),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: MyNetColors.background.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: MyNetColors.border),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    shareLink,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: MyNetColors.textMuted,
                      fontFamily: 'Consolas',
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: shareLink));
            if (context.mounted) {
              showAppSnack(context, '分享链接已复制到剪贴板');
            }
          },
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: const Text('复制分享链接'),
        ),
      ],
    );
  }
}

class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  final MobileScannerController _scannerController = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _handled = true;
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描节点二维码'),
        backgroundColor: MyNetColors.sidebar,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scannerController,
            onDetect: _onDetect,
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: MyNetColors.background.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: MyNetColors.border),
              ),
              child: const Text(
                '将分享链接或订阅二维码对准取景框即可自动识别',
                style: TextStyle(fontSize: 13, color: MyNetColors.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
