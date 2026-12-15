import '../util/ids.dart';

/// A locally cached sing-box rule-set.
class RuleSetEntry {
  String id;
  String name;
  String url;

  /// `binary` for `.srs`, `source` for JSON rule-set source files.
  String format;
  String sha256;
  bool enabled;
  String? lastUpdatedAt;
  String? lastError;
  String createdAt;

  RuleSetEntry({
    String? id,
    required this.name,
    required this.url,
    this.format = 'auto',
    this.sha256 = '',
    this.enabled = true,
    this.lastUpdatedAt,
    this.lastError,
    String? createdAt,
  }) : id = id ?? newId('rs'),
       createdAt = createdAt ?? DateTime.now().toUtc().toIso8601String();

  String get tag => id;

  String get fileName => format == 'binary' ? '$id.srs' : '$id.json';

  factory RuleSetEntry.fromJson(Map<String, dynamic> json) {
    return RuleSetEntry(
      id: json['id'] as String?,
      name: json['name'] as String? ?? '',
      url: json['url'] as String? ?? '',
      format: json['format'] as String? ?? 'auto',
      sha256: json['sha256'] as String? ?? '',
      enabled: json['enabled'] as bool? ?? true,
      lastUpdatedAt: json['lastUpdatedAt'] as String?,
      lastError: json['lastError'] as String?,
      createdAt: json['createdAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'format': format,
    'sha256': sha256,
    'enabled': enabled,
    'lastUpdatedAt': lastUpdatedAt,
    'lastError': lastError,
    'createdAt': createdAt,
  };
}
