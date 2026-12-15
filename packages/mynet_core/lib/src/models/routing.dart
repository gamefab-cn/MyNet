import '../util/ids.dart';

enum RuleKind {
  domain,
  domainSuffix,
  domainKeyword,
  ipCidr,
  port,
  processName,
  ruleSet;

  static RuleKind fromWire(String? value) {
    return RuleKind.values.firstWhere(
      (e) => e.name == value,
      orElse: () => RuleKind.domainSuffix,
    );
  }
}

enum RouteAction {
  proxy,
  direct,
  block;

  static RouteAction fromWire(String? value) {
    return RouteAction.values.firstWhere(
      (e) => e.name == value,
      orElse: () => RouteAction.proxy,
    );
  }
}

class RoutingRule {
  String id;
  RuleKind kind;
  String value;
  RouteAction action;
  bool enabled;

  RoutingRule({
    String? id,
    required this.kind,
    required this.value,
    required this.action,
    this.enabled = true,
  }) : id = id ?? newId('rule');

  factory RoutingRule.fromJson(Map<String, dynamic> json) {
    return RoutingRule(
      id: json['id'] as String?,
      kind: RuleKind.fromWire(json['kind'] as String?),
      value: json['value'] as String? ?? '',
      action: RouteAction.fromWire(json['action'] as String?),
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'value': value,
    'action': action.name,
    'enabled': enabled,
  };
}

class RoutingConfig {
  static const int currentSchemaVersion = 1;
  int schemaVersion;
  List<RoutingRule> rules;

  RoutingConfig({
    this.schemaVersion = currentSchemaVersion,
    List<RoutingRule>? rules,
  }) : rules = rules ?? [];

  factory RoutingConfig.fromJson(Map<String, dynamic> json) {
    return RoutingConfig(
      schemaVersion:
          (json['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion,
      rules: (json['rules'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(RoutingRule.fromJson)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'rules': rules.map((e) => e.toJson()).toList(),
  };
}
