import 'package:material_ui/material_ui.dart';
import 'package:mynet_core/mynet_core.dart';

import '../../app_controller.dart';
import '../../platform/app_platform.dart';
import '../theme.dart';
import '../widgets.dart';

class RoutingPage extends StatelessWidget {
  final AppController controller;

  const RoutingPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final ruleMode = controller.settings.routingMode == RoutingMode.rule;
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
                title: '路由',
                subtitle: '规则按从上到下的顺序匹配；已连接规则模式时修改会自动重新连接生效',
                trailing: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _showRuleSetDialog(context),
                      icon: const Icon(Icons.rule_folder_outlined, size: 17),
                      label: const Text('规则集'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _showAddRuleDialog(context),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('添加规则'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Panel(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '路由模式',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: MyNetColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SegmentedButton<RoutingMode>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: RoutingMode.rule,
                              label: Text('规则'),
                              icon: Icon(Icons.alt_route_rounded, size: 17),
                            ),
                            ButtonSegment(
                              value: RoutingMode.global,
                              label: Text('全局'),
                              icon: Icon(Icons.public_rounded, size: 17),
                            ),
                            ButtonSegment(
                              value: RoutingMode.direct,
                              label: Text('直连'),
                              icon: Icon(Icons.call_split_rounded, size: 17),
                            ),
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
                        Text(
                          switch (controller.settings.routingMode) {
                            RoutingMode.rule => '按规则分流，未匹配流量走当前节点',
                            RoutingMode.global => '所有流量都走当前节点',
                            RoutingMode.direct => '所有流量直连，不使用代理节点',
                          },
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: MyNetColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    if (!AppPlatform.isMobile) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            '全局快捷键：',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: MyNetColors.textMuted,
                            ),
                          ),
                          for (final mode in RoutingMode.values)
                            Pill(
                              label:
                                  '${routingLabel(mode)} '
                                  '${controller.settings.routingHotkeys.forMode(mode).isEmpty ? '未设置' : controller.settings.routingHotkeys.forMode(mode)}',
                              color: controller.settings.routingMode == mode
                                  ? MyNetColors.accent
                                  : MyNetColors.textMuted,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const InfoBanner(
                icon: Icons.rule_rounded,
                color: MyNetColors.cyan,
                message:
                    '规则模式内置“私有/局域网地址直连”，新增自定义规则默认置顶于规则集之前。'
                    '系统代理与 TUN 均自动嗅探域名；按进程名分流仅在 TUN 模式生效。',
              ),
              if (controller.configDirty) ...[
                const SizedBox(height: 10),
                InfoBanner(
                  message: '路由规则或配置已修改，重新连接后生效。',
                  action: TextButton(
                    onPressed: controller.busy ? null : controller.reconnect,
                    child: const Text('重新连接'),
                  ),
                ),
              ],
              if (ruleMode && _hasCustomRuleAfterRuleSet()) ...[
                const SizedBox(height: 10),
                const InfoBanner(
                  icon: Icons.low_priority_rounded,
                  message: '检测到部分自定义规则位于规则集之后，可能被上方规则集提前命中；点击 ↑ 上移可提高优先级。',
                  color: MyNetColors.orange,
                ),
              ],
              if (!ruleMode) ...[
                const SizedBox(height: 12),
                const InfoBanner(
                  icon: Icons.info_outline_rounded,
                  message: '当前不是规则模式，下方规则暂不生效。',
                  color: MyNetColors.orange,
                ),
              ],
              const SizedBox(height: 14),
              Expanded(
                child: controller.routing.rules.isEmpty
                    ? EmptyState(
                        icon: Icons.alt_route_rounded,
                        title: '还没有自定义规则',
                        message:
                            '添加域名、IP 段、端口、进程或规则集匹配，决定它们走代理、直连还是阻断。\n'
                            '未匹配的流量按“路由模式”的默认行为处理。',
                        action: FilledButton.icon(
                          onPressed: () => _showAddRuleDialog(context),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('添加第一条规则'),
                        ),
                      )
                    : Opacity(
                        opacity: ruleMode ? 1 : 0.55,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 28),
                          itemCount: controller.routing.rules.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final rule = controller.routing.rules[index];
                            return _RuleTile(
                              rule: rule,
                              index: index,
                              total: controller.routing.rules.length,
                              controller: controller,
                              interactive: ruleMode,
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showAddRuleDialog(BuildContext context) async {
    final rule = await showDialog<RoutingRule>(
      context: context,
      builder: (_) => _AddRuleDialog(ruleSets: controller.ruleSets),
    );
    if (rule == null) return;
    controller.addRule(rule.kind, rule.value, rule.action);
    if (!context.mounted) return;
    final autoApplied =
        controller.connected &&
        controller.settings.routingMode == RoutingMode.rule;
    showAppSnack(
      context,
      autoApplied ? '规则已添加，正在重新连接生效' : '规则已添加',
    );
  }

  bool _hasCustomRuleAfterRuleSet() {
    var seenRuleSet = false;
    for (final rule in controller.routing.rules) {
      if (!rule.enabled) continue;
      if (rule.kind == RuleKind.ruleSet) {
        seenRuleSet = true;
      } else if (seenRuleSet) {
        return true;
      }
    }
    return false;
  }

  Future<void> _showRuleSetDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _RuleSetManagerDialog(controller: controller),
    );
  }
}

class _RuleTile extends StatelessWidget {
  final RoutingRule rule;
  final int index;
  final int total;
  final AppController controller;
  final bool interactive;

  const _RuleTile({
    required this.rule,
    required this.index,
    required this.total,
    required this.controller,
    required this.interactive,
  });

  @override
  Widget build(BuildContext context) {
    final actionColor = ruleActionColor(rule.action);
    final displayValue = rule.kind == RuleKind.ruleSet
        ? rule.value
              .split(',')
              .map((tag) {
                final name = controller.findRuleSet(tag.trim())?.name;
                return name ?? tag.trim();
              })
              .join('、')
        : rule.value;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 520;
        final leading = Row(
          children: [
            Switch(
              value: rule.enabled,
              onChanged: interactive
                  ? (value) => controller.updateRuleEnabled(rule.id, value)
                  : null,
            ),
            const SizedBox(width: 6),
            Pill(label: ruleKindLabel(rule.kind), color: MyNetColors.cyan),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                displayValue,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: MyNetColors.text,
                  fontFamily: 'Consolas',
                ),
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 10),
              Pill(label: ruleActionLabel(rule.action), color: actionColor),
            ],
          ],
        );
        final controls = Row(
          mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (compact) ...[
              const SizedBox(width: 6),
              Pill(label: ruleActionLabel(rule.action), color: actionColor),
              const Spacer(),
            ] else
              const SizedBox(width: 10),
            IconButton(
              tooltip: '上移',
              onPressed: interactive && index > 0
                  ? () => controller.moveRule(rule.id, -1)
                  : null,
              icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
            ),
            IconButton(
              tooltip: '下移',
              onPressed: interactive && index < total - 1
                  ? () => controller.moveRule(rule.id, 1)
                  : null,
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
            ),
            IconButton(
              tooltip: '删除',
              onPressed: interactive
                  ? () => controller.deleteRule(rule.id)
                  : null,
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: MyNetColors.textMuted,
              ),
            ),
          ],
        );
        return Panel(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [leading, controls],
                )
              : Row(children: [Expanded(child: leading), controls]),
        );
      },
    );
  }
}

class _AddRuleDialog extends StatefulWidget {
  final List<RuleSetEntry> ruleSets;

  const _AddRuleDialog({required this.ruleSets});

  @override
  State<_AddRuleDialog> createState() => _AddRuleDialogState();
}

class _AddRuleDialogState extends State<_AddRuleDialog> {
  final TextEditingController _value = TextEditingController();
  RuleKind _kind = RuleKind.domainSuffix;
  RouteAction _action = RouteAction.proxy;
  String? _ruleSetTag;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  String get _hint {
    return switch (_kind) {
      RuleKind.domain => '例如 example.com（精确匹配）',
      RuleKind.domainSuffix => '例如 example.com（同时匹配其子域名）',
      RuleKind.domainKeyword => '例如 google',
      RuleKind.ipCidr => '例如 10.0.0.0/8，多个值用逗号分隔',
      RuleKind.port => '例如 443 或 80,443（多个端口用逗号分隔）',
      RuleKind.processName => '例如 chrome.exe（仅 TUN 模式生效）',
      RuleKind.ruleSet => '例如已添加的规则集 tag，多个用逗号分隔',
    };
  }

  void _submit() {
    final value = _kind == RuleKind.ruleSet
        ? (_ruleSetTag ?? '')
        : _value.text.trim();
    if (value.isEmpty) {
      setState(() => _error = _kind == RuleKind.ruleSet ? '请选择规则集' : '请输入匹配值');
      return;
    }
    if (_kind == RuleKind.port) {
      final tokens = value
          .split(RegExp(r'[,，;；\s]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final valid =
          tokens.isNotEmpty &&
          tokens.every((t) {
            final p = int.tryParse(t);
            return p != null && p >= 1 && p <= 65535;
          });
      if (!valid) {
        setState(() => _error = '端口必须是 1–65535 的整数（多个用逗号分隔）');
        return;
      }
    }
    Navigator.of(context)
        .pop(RoutingRule(kind: _kind, value: value, action: _action));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加路由规则'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            DropdownButtonFormField<RuleKind>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: '匹配类型'),
              dropdownColor: MyNetColors.panelElevated,
              items: RuleKind.values
                  .map(
                    (kind) => DropdownMenuItem(
                      value: kind,
                      child: Text(ruleKindLabel(kind)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _kind = value;
                    _error = null;
                    if (value == RuleKind.ruleSet && _ruleSetTag == null) {
                      final enabled = widget.ruleSets
                          .where((entry) => entry.enabled)
                          .toList();
                      if (enabled.isNotEmpty) {
                        _ruleSetTag = enabled.first.tag;
                      }
                    }
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            if (_kind == RuleKind.ruleSet)
              DropdownButtonFormField<String>(
                initialValue: _ruleSetTag,
                decoration: InputDecoration(
                  labelText: '规则集',
                  helperText: widget.ruleSets.isEmpty
                      ? '请先在右上角“规则集”中下载规则集'
                      : '规则集在连接时编译为 sing-box 本地 rule_set',
                ),
                dropdownColor: MyNetColors.panelElevated,
                items: widget.ruleSets
                    .where((entry) => entry.enabled)
                    .map(
                      (entry) => DropdownMenuItem(
                        value: entry.tag,
                        child: Text(entry.name),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _ruleSetTag = value);
                },
              )
            else
              TextField(
                controller: _value,
                decoration: InputDecoration(
                  labelText: '匹配值',
                  hintText: _hint,
                  helperText: _kind == RuleKind.processName
                      ? '系统代理模式无法识别进程，规则会自动忽略。'
                      : null,
                ),
                onSubmitted: (_) => _submit(),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RouteAction>(
              initialValue: _action,
              decoration: const InputDecoration(labelText: '命中后动作'),
              dropdownColor: MyNetColors.panelElevated,
              items: RouteAction.values
                  .map(
                    (action) => DropdownMenuItem(
                      value: action,
                      child: Text(ruleActionLabel(action)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _action = value);
              },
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('添加')),
      ],
    );
  }
}

class _RuleSetManagerDialog extends StatefulWidget {
  final AppController controller;

  const _RuleSetManagerDialog({required this.controller});

  @override
  State<_RuleSetManagerDialog> createState() => _RuleSetManagerDialogState();
}

class _RuleSetManagerDialogState extends State<_RuleSetManagerDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _url = TextEditingController();
  final TextEditingController _sha256 = TextEditingController();
  RuleSetMirrorSource _mirrorSource = RuleSetMirrorSource.metaCubeXCdn;
  String? _selectedPresetId;
  bool _working = false;
  String? _error;

  AppController get controller => widget.controller;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _sha256.dispose();
    super.dispose();
  }

  RuleSetPreset? _findPreset(String? id) {
    if (id == null) return null;
    for (final preset in defaultRuleSetPresets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  void _applyPreset(String? presetId, RuleSetMirrorSource source) {
    final preset = _findPreset(presetId);
    if (preset == null) return;
    _name.text = preset.name;
    _url.text = preset.buildUrl(source);
    _sha256.clear();
  }

  Future<void> _add() async {
    if (_working) return;
    final url = _url.text.trim();
    if (url.isEmpty) {
      setState(() => _error = '请输入规则集 URL');
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });
    final before = controller.ruleSets.length;
    try {
      await controller.addRuleSet(
        name: _name.text.trim(),
        url: url,
        sha256: _sha256.text.trim(),
      );
      if (mounted) {
        _name.clear();
        _url.clear();
        _sha256.clear();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
        if (controller.ruleSets.length > before) {
          _name.clear();
          _url.clear();
          _sha256.clear();
        }
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _update(RuleSetEntry entry) async {
    if (_working || controller.busy) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await controller.updateRuleSet(entry.id);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _delete(RuleSetEntry entry) async {
    if (_working || controller.busy) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '删除规则集',
      message: '删除“${entry.name}”后，所有引用该规则集的路由规则也会被移除。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await controller.deleteRuleSet(entry.id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final entries = controller.ruleSets;
    return AlertDialog(
      title: const Text('规则集管理'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '下载并缓存 sing-box 的 .srs 二进制或 JSON source 规则集。'
                '安全起见，提权助手只允许加载云梭规则集目录内的本地文件，不允许远程/内联规则集。',
                style: TextStyle(
                  fontSize: 12,
                  color: MyNetColors.textMuted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<RuleSetMirrorSource>(
                initialValue: _mirrorSource,
                isExpanded: true,
                dropdownColor: MyNetColors.panelElevated,
                decoration: const InputDecoration(
                  labelText: '规则集镜像源',
                  isDense: true,
                ),
                items: RuleSetMirrorSource.values
                    .map(
                      (source) => DropdownMenuItem(
                        value: source,
                        child: Text(
                          source.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _working
                    ? null
                    : (source) {
                        if (source == null) return;
                        setState(() {
                          _mirrorSource = source;
                          _applyPreset(_selectedPresetId, source);
                        });
                      },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _selectedPresetId,
                isExpanded: true,
                dropdownColor: MyNetColors.panelElevated,
                decoration: const InputDecoration(
                  labelText: '默认规则集列表',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      '自定义 URL（手动填写）',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                  for (final preset in defaultRuleSetPresets)
                    DropdownMenuItem<String?>(
                      value: preset.id,
                      child: Text(
                        '${preset.name} · ${preset.description}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                ],
                onChanged: _working
                    ? null
                    : (presetId) {
                        setState(() {
                          _selectedPresetId = presetId;
                          _error = null;
                          if (presetId != null) {
                            _applyPreset(presetId, _mirrorSource);
                          }
                        });
                      },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: '名称（可选）',
                        hintText: '例如：geosite-cn',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: TextField(
                      controller: _url,
                      decoration: const InputDecoration(
                        labelText: '规则集 URL',
                        hintText: 'https://.../geosite-cn.srs',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _sha256,
                      decoration: const InputDecoration(
                        labelText: '期望的 SHA-256（可选，留空则不固定哈希）',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _working || controller.busy ? null : _add,
                    icon: _working
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded, size: 17),
                    label: Text(_working ? '处理中…' : '添加并下载'),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(fontSize: 12, color: MyNetColors.red),
                ),
              ],
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              if (entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      '还没有规则集。可在路由规则中通过“规则集”类型引用已下载的规则集。',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: MyNetColors.textMuted,
                      ),
                    ),
                  ),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < entries.length; i++) ...[
                      () {
                        final entry = entries[i];
                        return Container(
                          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                          decoration: BoxDecoration(
                            color: MyNetColors.background.withValues(
                              alpha: 0.4,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: MyNetColors.border),
                          ),
                          child: Row(
                            children: [
                              Switch(
                                value: entry.enabled,
                                onChanged: _working
                                    ? null
                                    : (value) async {
                                        await controller.toggleRuleSetEnabled(
                                          entry.id,
                                          value,
                                        );
                                        if (mounted) setState(() {});
                                      },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            entry.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: MyNetColors.text,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Pill(
                                          label: switch (entry.format) {
                                            'binary' => 'SRS',
                                            'source' => 'JSON',
                                            _ => '未知',
                                          },
                                          color: MyNetColors.cyan,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      LogRedactor.redactUrl(entry.url),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: MyNetColors.textMuted,
                                        fontFamily: 'Consolas',
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      entry.lastUpdatedAt == null
                                          ? '尚未下载（首次连接时自动下载）'
                                          : '上次更新：${formatTimestamp(entry.lastUpdatedAt)}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: MyNetColors.textMuted,
                                      ),
                                    ),
                                    if (entry.lastError != null) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        entry.lastError!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: MyNetColors.orange,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '更新',
                                onPressed: _working || controller.busy
                                    ? null
                                    : () => _update(entry),
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 19,
                                ),
                              ),
                              IconButton(
                                tooltip: '删除',
                                onPressed: _working || controller.busy
                                    ? null
                                    : () => _delete(entry),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                  color: MyNetColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        );
                      }(),
                      if (i + 1 < entries.length) const SizedBox(height: 8),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
