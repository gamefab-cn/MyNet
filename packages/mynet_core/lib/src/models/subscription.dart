import '../util/ids.dart';

class Subscription {
  String id;
  String name;
  String url;
  String format;
  String userAgent;
  bool autoUpdate;
  int updateIntervalMinutes;
  String? lastSuccessAt;
  String? lastError;
  int nodeCount;
  String createdAt;

  Subscription({
    String? id,
    required this.name,
    required this.url,
    this.format = 'auto',
    this.userAgent = 'MyNet/1.0 sing-box',
    this.autoUpdate = true,
    this.updateIntervalMinutes = 1440,
    this.lastSuccessAt,
    this.lastError,
    this.nodeCount = 0,
    String? createdAt,
  }) : id = id ?? newId('sub'),
       createdAt = createdAt ?? DateTime.now().toUtc().toIso8601String();

  factory Subscription.fromJson(Map<String, dynamic> json) {
    return Subscription(
      id: json['id'] as String?,
      name: json['name'] as String? ?? '订阅',
      url: json['url'] as String? ?? '',
      format: json['format'] as String? ?? 'auto',
      userAgent: json['userAgent'] as String? ?? 'MyNet/1.0 sing-box',
      autoUpdate: json['autoUpdate'] as bool? ?? true,
      updateIntervalMinutes:
          (json['updateIntervalMinutes'] as num?)?.toInt() ?? 1440,
      lastSuccessAt: json['lastSuccessAt'] as String?,
      lastError: json['lastError'] as String?,
      nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'format': format,
    'userAgent': userAgent,
    'autoUpdate': autoUpdate,
    'updateIntervalMinutes': updateIntervalMinutes,
    'lastSuccessAt': lastSuccessAt,
    'lastError': lastError,
    'nodeCount': nodeCount,
    'createdAt': createdAt,
  };

  bool isDue(DateTime now) {
    if (!autoUpdate) return false;
    final last = DateTime.tryParse(lastSuccessAt ?? '');
    if (last == null) return true;
    return now.difference(last) >= Duration(minutes: updateIntervalMinutes);
  }
}
