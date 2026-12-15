import 'package:flutter/services.dart';
import 'package:mynet_core/mynet_core.dart';

/// Bridges configurable global Windows hotkeys with the native runner window.
class DesktopHotkeys {
  static const MethodChannel _channel = MethodChannel('yunsuo/hotkeys');

  void attach(void Function(RoutingMode mode) onTriggered) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onHotkey' && call.arguments is String) {
        final mode = RoutingMode.fromWire(call.arguments as String);
        onTriggered(mode);
      }
    });
  }

  void detach() {
    _channel.setMethodCallHandler(null);
  }

  /// Registers all valid routing mode hotkeys on Windows and returns any modes
  /// that failed to register (e.g. due to OS conflicts).
  Future<List<RoutingMode>> apply(RoutingHotkeys hotkeys) async {
    final payload = <String, Map<String, int>>{};
    for (final mode in RoutingMode.values) {
      final raw = hotkeys.forMode(mode);
      final spec = HotkeySpec.tryParse(raw);
      if (spec != null) {
        payload[mode.name] = {'modifiers': spec.modifiers, 'vk': spec.vkCode};
      }
    }
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'setHotkeys',
        payload,
      );
      final rawFailed = result?['failed'];
      if (rawFailed is List) {
        return rawFailed
            .whereType<String>()
            .map(RoutingMode.fromWire)
            .toList();
      }
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}
