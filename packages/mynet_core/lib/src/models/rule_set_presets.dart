import 'routing.dart';
import 'rule_set.dart';

/// Mirror sources for default sing-box binary rule-sets (`.srs`).
enum RuleSetMirrorSource {
  metaCubeXCdn('MetaCubeX/meta-rules-dat (CDN)'),
  metaCubeXGhProxy('MetaCubeX/meta-rules-dat (gh-proxy)'),
  metaCubeXDirect('MetaCubeX/meta-rules-dat'),
  sagerNetCdn('SagerNet/sing-geo (CDN)'),
  sagerNetGhProxy('SagerNet/sing-geo (gh-proxy)'),
  sagerNetDirect('SagerNet/sing-geo');

  final String label;

  const RuleSetMirrorSource(this.label);
}

enum RuleSetPresetKind { geosite, geoip }

/// A curated rule-set entry that resolves to a `.srs` URL across multiple mirrors.
class RuleSetPreset {
  final String id;
  final String name;
  final String description;
  final RuleSetPresetKind kind;
  final String metaCubeXPath;
  final String sagerNetFile;

  const RuleSetPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.kind,
    required this.metaCubeXPath,
    required this.sagerNetFile,
  });

  String buildUrl(RuleSetMirrorSource source) {
    switch (source) {
      case RuleSetMirrorSource.metaCubeXDirect:
        return 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/$metaCubeXPath';
      case RuleSetMirrorSource.metaCubeXGhProxy:
        return 'https://gh-proxy.com/https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/$metaCubeXPath';
      case RuleSetMirrorSource.metaCubeXCdn:
        return 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@sing/geo/$metaCubeXPath';
      case RuleSetMirrorSource.sagerNetDirect:
        final repo = kind == RuleSetPresetKind.geosite
            ? 'sing-geosite'
            : 'sing-geoip';
        return 'https://raw.githubusercontent.com/SagerNet/$repo/rule-set/$sagerNetFile';
      case RuleSetMirrorSource.sagerNetGhProxy:
        final repo = kind == RuleSetPresetKind.geosite
            ? 'sing-geosite'
            : 'sing-geoip';
        return 'https://gh-proxy.com/https://raw.githubusercontent.com/SagerNet/$repo/rule-set/$sagerNetFile';
      case RuleSetMirrorSource.sagerNetCdn:
        final repo = kind == RuleSetPresetKind.geosite
            ? 'sing-geosite'
            : 'sing-geoip';
        return 'https://cdn.jsdelivr.net/gh/SagerNet/$repo@rule-set/$sagerNetFile';
    }
  }
}

/// Curated default sing-box `.srs` rule-set presets for common China / overseas /
/// ad-blocking routing scenarios.
const List<RuleSetPreset> defaultRuleSetPresets = [
  RuleSetPreset(
    id: 'geosite-cn',
    name: 'geosite-cn',
    description: '中国大陆常见域名（直连推荐）',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/cn.srs',
    sagerNetFile: 'geosite-cn.srs',
  ),
  RuleSetPreset(
    id: 'geoip-cn',
    name: 'geoip-cn',
    description: '中国大陆 IP 段（直连推荐）',
    kind: RuleSetPresetKind.geoip,
    metaCubeXPath: 'geoip/cn.srs',
    sagerNetFile: 'geoip-cn.srs',
  ),
  RuleSetPreset(
    id: 'geosite-geolocation-!cn',
    name: 'geosite-geolocation-!cn',
    description: '非中国大陆常见域名（代理推荐）',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/geolocation-!cn.srs',
    sagerNetFile: 'geosite-geolocation-!cn.srs',
  ),
  RuleSetPreset(
    id: 'geosite-category-ads-all',
    name: 'geosite-category-ads-all',
    description: '常见广告与追踪域名（阻断推荐）',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/category-ads-all.srs',
    sagerNetFile: 'geosite-category-ads-all.srs',
  ),
  RuleSetPreset(
    id: 'geosite-private',
    name: 'geosite-private',
    description: '局域网与私有域名（直连）',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/private.srs',
    sagerNetFile: 'geosite-private.srs',
  ),
  RuleSetPreset(
    id: 'geoip-private',
    name: 'geoip-private',
    description: '局域网与私有 IP 段（直连）',
    kind: RuleSetPresetKind.geoip,
    metaCubeXPath: 'geoip/private.srs',
    sagerNetFile: 'geoip-private.srs',
  ),
  RuleSetPreset(
    id: 'geosite-google',
    name: 'geosite-google',
    description: 'Google 服务域名',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/google.srs',
    sagerNetFile: 'geosite-google.srs',
  ),
  RuleSetPreset(
    id: 'geosite-github',
    name: 'geosite-github',
    description: 'GitHub 服务域名',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/github.srs',
    sagerNetFile: 'geosite-github.srs',
  ),
  RuleSetPreset(
    id: 'geosite-openai',
    name: 'geosite-openai',
    description: 'OpenAI / ChatGPT 域名',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/openai.srs',
    sagerNetFile: 'geosite-openai.srs',
  ),
  RuleSetPreset(
    id: 'geosite-youtube',
    name: 'geosite-youtube',
    description: 'YouTube 视频服务域名',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/youtube.srs',
    sagerNetFile: 'geosite-youtube.srs',
  ),
  RuleSetPreset(
    id: 'geosite-telegram',
    name: 'geosite-telegram',
    description: 'Telegram 域名',
    kind: RuleSetPresetKind.geosite,
    metaCubeXPath: 'geosite/telegram.srs',
    sagerNetFile: 'geosite-telegram.srs',
  ),
  RuleSetPreset(
    id: 'geoip-telegram',
    name: 'geoip-telegram',
    description: 'Telegram 服务器 IP 段',
    kind: RuleSetPresetKind.geoip,
    metaCubeXPath: 'geoip/telegram.srs',
    sagerNetFile: 'geoip-telegram.srs',
  ),
];

const String defaultRuleSetCnId = 'rs_geosite_cn';
const String defaultRuleSetNonCnId = 'rs_geosite_geolocation_not_cn';

/// Default rule-sets provisioned for fresh installations (`geosite-cn` and
/// `geosite-geolocation-!cn` from MetaCubeX CDN).
List<RuleSetEntry> createDefaultRuleSets() => [
  RuleSetEntry(
    id: defaultRuleSetCnId,
    name: 'geosite-cn',
    url:
        'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@sing/geo/geosite/cn.srs',
    format: 'binary',
    enabled: true,
  ),
  RuleSetEntry(
    id: defaultRuleSetNonCnId,
    name: 'geosite-geolocation-!cn',
    url:
        'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@sing/geo/geosite/geolocation-!cn.srs',
    format: 'binary',
    enabled: true,
  ),
];

/// Default routing rules for fresh installations: non-CN domains via proxy,
/// CN domains direct, matching top-to-bottom.
RoutingConfig createDefaultRoutingConfig() => RoutingConfig(
  rules: [
    RoutingRule(
      id: 'rule_default_non_cn_proxy',
      kind: RuleKind.ruleSet,
      value: defaultRuleSetNonCnId,
      action: RouteAction.proxy,
      enabled: true,
    ),
    RoutingRule(
      id: 'rule_default_cn_direct',
      kind: RuleKind.ruleSet,
      value: defaultRuleSetCnId,
      action: RouteAction.direct,
      enabled: true,
    ),
  ],
);
