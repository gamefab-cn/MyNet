import 'dart:async';

import 'package:flutter/services.dart';

class InstalledAppInfo {
  final String packageName;
  final String label;

  const InstalledAppInfo({required this.packageName, required this.label});
}

/// Bridges Android `VpnService`, `libbox`, package list, and APK installation.
class AndroidVpnBridge {
  static const MethodChannel _channel = MethodChannel('yunsuo/android_vpn');
  static const EventChannel _events = EventChannel('yunsuo/android_vpn_events');

  Stream<Map<String, dynamic>>? _eventStream;

  Stream<Map<String, dynamic>> get events {
    return _eventStream ??= _events
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => (event as Map).cast<String, dynamic>());
  }

  Future<bool> prepareVpn() async {
    try {
      final ok = await _channel.invokeMethod<bool>('prepareVpn');
      return ok ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> startVpn({
    required String configJson,
    required String profileName,
  }) async {
    await _channel.invokeMethod<void>('startVpn', {
      'configJson': configJson,
      'profileName': profileName,
    });
  }

  Future<void> stopVpn() async {
    try {
      await _channel.invokeMethod<void>('stopVpn');
    } on MissingPluginException {
      // Ignore in tests or unsupported platforms.
    }
  }

  Future<Map<String, dynamic>> getStatus() async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getStatus');
      return res ?? const {'running': false};
    } on MissingPluginException {
      return const {'running': false};
    }
  }

  Future<String?> checkConfig(String configJson) async {
    try {
      return await _channel.invokeMethod<String>('checkConfig', {
        'configJson': configJson,
      });
    } on MissingPluginException {
      return null;
    }
  }

  Future<List<InstalledAppInfo>> listInstalledApps() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('listInstalledApps');
      if (raw == null) return const [];
      final apps = <InstalledAppInfo>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final pkg = (item['packageName']?.toString() ?? '').trim();
        final label = (item['label']?.toString() ?? '').trim();
        if (pkg.isEmpty) continue;
        apps.add(
          InstalledAppInfo(
            packageName: pkg,
            label: label.isEmpty ? pkg : label,
          ),
        );
      }
      return apps;
    } on MissingPluginException {
      return const [];
    }
  }

  Future<void> installApk(String apkPath) async {
    await _channel.invokeMethod<void>('installApk', {'apkPath': apkPath});
  }

  Future<void> openVpnSettings() async {
    try {
      await _channel.invokeMethod<void>('openVpnSettings');
    } on MissingPluginException {
      // Ignore in tests or unsupported platforms.
    }
  }
}
