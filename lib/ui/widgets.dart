import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:qr/qr.dart';

import 'theme.dart';

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Material(
      color: color ?? MyNetColors.panel,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: MyNetColors.border),
          ),
          child: content,
        ),
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final titleColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: compact ? 22 : 26,
                fontWeight: FontWeight.w700,
                color: MyNetColors.text,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: const TextStyle(
                  fontSize: 13,
                  color: MyNetColors.textMuted,
                ),
              ),
            ],
          ],
        );
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleColumn,
              if (trailing != null) ...[const SizedBox(height: 12), trailing!],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: titleColumn),
            ?trailing,
          ],
        );
      },
    );
  }
}

class Pill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const Pill({super.key, required this.label, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class InfoBanner extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color color;
  final Widget? action;

  const InfoBanner({
    super.key,
    required this.message,
    this.icon = Icons.info_outline,
    this.color = MyNetColors.orange,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final trailing = action;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12.5,
                color: MyNetColors.text,
                height: 1.35,
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing],
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: MyNetColors.accent.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: MyNetColors.accent),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: MyNetColors.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                color: MyNetColors.textMuted,
                height: 1.4,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

String protocolLabel(ProxyProtocol protocol) {
  return switch (protocol) {
    ProxyProtocol.vless => 'VLESS',
    ProxyProtocol.vmess => 'VMess',
    ProxyProtocol.shadowsocks => 'SS',
    ProxyProtocol.ssr => 'SSR',
    ProxyProtocol.trojan => 'Trojan',
    ProxyProtocol.hysteria1 => 'HY1',
    ProxyProtocol.hysteria2 => 'HY2',
    ProxyProtocol.tuic => 'TUIC',
  };
}

Color protocolColor(ProxyProtocol protocol) {
  return switch (protocol) {
    ProxyProtocol.vless => MyNetColors.accent,
    ProxyProtocol.vmess => MyNetColors.cyan,
    ProxyProtocol.shadowsocks => MyNetColors.green,
    ProxyProtocol.ssr => const Color(0xFFFFC857),
    ProxyProtocol.trojan => MyNetColors.orange,
    ProxyProtocol.hysteria1 => const Color(0xFFB388FF),
    ProxyProtocol.hysteria2 => const Color(0xFFFF8AB6),
    ProxyProtocol.tuic => const Color(0xFF8AB4FF),
  };
}

String routingLabel(RoutingMode mode) {
  return switch (mode) {
    RoutingMode.rule => '规则',
    RoutingMode.global => '全局',
    RoutingMode.direct => '直连',
  };
}

String ruleKindLabel(RuleKind kind) {
  return switch (kind) {
    RuleKind.domain => '域名',
    RuleKind.domainSuffix => '域名后缀',
    RuleKind.domainKeyword => '域名关键字',
    RuleKind.ipCidr => 'IP 段',
    RuleKind.port => '端口',
    RuleKind.processName => '进程名',
    RuleKind.ruleSet => '规则集',
  };
}

String ruleActionLabel(RouteAction action) {
  return switch (action) {
    RouteAction.proxy => '代理',
    RouteAction.direct => '直连',
    RouteAction.block => '阻断',
  };
}

Color ruleActionColor(RouteAction action) {
  return switch (action) {
    RouteAction.proxy => MyNetColors.accent,
    RouteAction.direct => MyNetColors.green,
    RouteAction.block => MyNetColors.red,
  };
}

String formatTimestamp(String? iso) {
  if (iso == null || iso.isEmpty) return '从未';
  final time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) return iso;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

void showAppSnack(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? const Color(0xFF3A1820) : null,
      ),
    );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: MyNetColors.red)
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

class CopyableText extends StatelessWidget {
  final String text;
  final TextStyle? style;

  const CopyableText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) showAppSnack(context, '已复制');
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: SelectableText(
          text,
          style:
              style ??
              const TextStyle(
                fontSize: 12,
                color: MyNetColors.textMuted,
                fontFamily: 'Consolas',
              ),
        ),
      ),
    );
  }
}

/// Renders a QR code matrix inside a white quiet-zone container.
class QrCodeView extends StatelessWidget {
  final String data;
  final double size;

  const QrCodeView({super.key, required this.data, this.size = 220});

  @override
  Widget build(BuildContext context) {
    QrImage? image;
    String? errorMessage;
    try {
      final code = QrCode.fromData(
        data: data,
        errorCorrectLevel: QrErrorCorrectLevel.M,
      );
      image = QrImage(code);
    } catch (e) {
      errorMessage = '内容过长或无法生成二维码：$e';
    }
    if (errorMessage != null || image == null) {
      return Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: MyNetColors.background.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: MyNetColors.border),
        ),
        child: Text(
          errorMessage ?? '无法生成二维码',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, color: MyNetColors.textMuted),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: CustomPaint(
        painter: _QrCodePainter(image),
        size: Size.square(size - 28),
      ),
    );
  }
}

class _QrCodePainter extends CustomPainter {
  final QrImage qrImage;

  const _QrCodePainter(this.qrImage);

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;
    final moduleSize = size.shortestSide / count;
    final paint = Paint()
      ..color = const Color(0xFF0A0E15)
      ..style = PaintingStyle.fill;
    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (!qrImage.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            col * moduleSize,
            row * moduleSize,
            moduleSize + 0.15,
            moduleSize + 0.15,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrCodePainter oldDelegate) =>
      oldDelegate.qrImage != qrImage;
}
