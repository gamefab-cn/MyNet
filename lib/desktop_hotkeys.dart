import 'package:flutter/services.dart';
import 'package:mynet_core/mynet_core.dart';

/// Bridges configurable global Windows hotkeys with the native runner window.
class DesktopHotkeys {
  static const MethodChannel _channel = MethodChannel('yunsuo/hotkeys');

  void attach(void Function(HotkeyAction action) onTriggered) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onHotkey' && call.arguments is String) {
        final action = HotkeyAction.fromWire(call.arguments as String);
        if (action != null) {
          onTriggered(action);
        }
      }
    });
  }

  void detach() {
    _channel.setMethodCallHandler(null);
  }

  /// Registers all valid global hotkeys on Windows and returns any actions
  /// that failed to register (e.g. due to OS conflicts).
  Future<List<HotkeyAction>> apply(RoutingHotkeys hotkeys) async {
    final payload = <String, Map<String, int>>{};
    for (final action in HotkeyAction.values) {
      final raw = hotkeys.forAction(action);
      final spec = HotkeySpec.tryParse(raw);
      if (spec != null) {
        payload[action.name] = {'modifiers': spec.modifiers, 'vk': spec.vkCode};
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
            .map(HotkeyAction.fromWire)
            .whereType<HotkeyAction>()
            .toList();
      }
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}
