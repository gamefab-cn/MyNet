const String helperStateFileName = 'helper.json';
const String helperVersion = '0.1.0';

class HelperState {
  final int pid;
  final int port;
  final String token;
  final String startedAt;
  final String version;

  const HelperState({
    required this.pid,
    required this.port,
    required this.token,
    required this.startedAt,
    this.version = helperVersion,
  });

  factory HelperState.fromJson(Map<String, dynamic> json) {
    return HelperState(
      pid: (json['pid'] as num?)?.toInt() ?? 0,
      port: (json['port'] as num?)?.toInt() ?? 0,
      token: json['token'] as String? ?? '',
      startedAt: json['startedAt'] as String? ?? '',
      version: json['version'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'pid': pid,
    'port': port,
    'token': token,
    'startedAt': startedAt,
    'version': version,
  };
}

class HelperStatus {
  final String state;
  final bool running;
  final int? corePid;
  final String? error;
  final String? configHash;
  final String? startedAt;
  final int? apiPort;

  const HelperStatus({
    required this.state,
    required this.running,
    this.corePid,
    this.error,
    this.configHash,
    this.startedAt,
    this.apiPort,
  });

  factory HelperStatus.fromJson(Map<String, dynamic> json) {
    return HelperStatus(
      state: json['state'] as String? ?? 'idle',
      running: json['running'] as bool? ?? false,
      corePid: (json['corePid'] as num?)?.toInt(),
      error: json['error'] as String?,
      configHash: json['configHash'] as String?,
      startedAt: json['startedAt'] as String?,
      apiPort: (json['apiPort'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
    'state': state,
    'running': running,
    'corePid': corePid,
    'error': error,
    'configHash': configHash,
    'startedAt': startedAt,
    'apiPort': apiPort,
  };
}

class HelperApiException implements Exception {
  final int statusCode;
  final String message;

  const HelperApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class UacCancelledException implements Exception {
  const UacCancelledException();

  @override
  String toString() => '用户取消了管理员授权';
}
