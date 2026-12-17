import '../models/app_settings.dart' show RoutingMode;

/// Parsed Win32 global hotkey combination (e.g. `Ctrl+Alt+1`).
class HotkeySpec {
  static const int modAlt = 0x0001;
  static const int modControl = 0x0002;
  static const int modShift = 0x0004;
  static const int modWin = 0x0008;

  final int modifiers;
  final int vkCode;
  final String displayLabel;

  const HotkeySpec({
    required this.modifiers,
    required this.vkCode,
    required this.displayLabel,
  });

  static const Map<String, int> _specialVkCodes = {
    'SPACE': 0x20,
    'TAB': 0x09,
    'ENTER': 0x0D,
    'RETURN': 0x0D,
    'BACKSPACE': 0x08,
    'INSERT': 0x2D,
    'INS': 0x2D,
    'DELETE': 0x2E,
    'DEL': 0x2E,
    'HOME': 0x24,
    'END': 0x23,
    'PAGEUP': 0x21,
    'PGUP': 0x21,
    'PAGEDOWN': 0x22,
    'PGDN': 0x22,
    'UP': 0x26,
    'ARROWUP': 0x26,
    'DOWN': 0x28,
    'ARROWDOWN': 0x28,
    'LEFT': 0x25,
    'ARROWLEFT': 0x25,
    'RIGHT': 0x27,
    'ARROWRIGHT': 0x27,
    '-': 0xBD,
    'MINUS': 0xBD,
    '=': 0xBB,
    'EQUAL': 0xBB,
    '[': 0xDB,
    ']': 0xDD,
    '\\': 0xDC,
    ';': 0xBA,
    "'": 0xDE,
    ',': 0xBC,
    '.': 0xBE,
    '/': 0xBF,
    '`': 0xC0,
  };

  static const Map<String, String> _canonicalKeyNames = {
    'SPACE': 'Space',
    'TAB': 'Tab',
    'ENTER': 'Enter',
    'RETURN': 'Enter',
    'BACKSPACE': 'Backspace',
    'INSERT': 'Insert',
    'INS': 'Insert',
    'DELETE': 'Delete',
    'DEL': 'Delete',
    'HOME': 'Home',
    'END': 'End',
    'PAGEUP': 'PageUp',
    'PGUP': 'PageUp',
    'PAGEDOWN': 'PageDown',
    'PGDN': 'PageDown',
    'UP': 'Up',
    'ARROWUP': 'Up',
    'DOWN': 'Down',
    'ARROWDOWN': 'Down',
    'LEFT': 'Left',
    'ARROWLEFT': 'Left',
    'RIGHT': 'Right',
    'ARROWRIGHT': 'Right',
    'MINUS': '-',
    'EQUAL': '=',
  };

  /// Parses a hotkey string such as `Ctrl+Alt+1`.
  ///
  /// Returns `null` if empty, missing a modifier key, or using an unsupported key.
  static HotkeySpec? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final tokens = trimmed
        .split('+')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (tokens.length < 2) return null;

    var modifiers = 0;
    String? keyToken;
    for (final token in tokens) {
      final upper = token.toUpperCase();
      switch (upper) {
        case 'CTRL':
        case 'CONTROL':
          modifiers |= modControl;
        case 'ALT':
          modifiers |= modAlt;
        case 'SHIFT':
          modifiers |= modShift;
        case 'WIN':
        case 'META':
        case 'SUPER':
          modifiers |= modWin;
        default:
          if (keyToken != null) return null;
          keyToken = token;
      }
    }

    if (modifiers == 0 || keyToken == null) return null;
    final resolved = _resolveKey(keyToken);
    if (resolved == null) return null;

    final label = _buildLabel(modifiers, resolved.$2);
    return HotkeySpec(
      modifiers: modifiers,
      vkCode: resolved.$1,
      displayLabel: label,
    );
  }

  /// Formats a hotkey string from modifier flags and a key label.
  ///
  /// Returns an empty string when no modifier is present or the key is unsupported.
  static String format({
    required bool ctrl,
    required bool alt,
    required bool shift,
    required bool meta,
    required String key,
  }) {
    var modifiers = 0;
    if (ctrl) modifiers |= modControl;
    if (alt) modifiers |= modAlt;
    if (shift) modifiers |= modShift;
    if (meta) modifiers |= modWin;
    if (modifiers == 0) return '';
    final resolved = _resolveKey(key.trim());
    if (resolved == null) return '';
    return _buildLabel(modifiers, resolved.$2);
  }

  static (int, String)? _resolveKey(String token) {
    final upper = token.toUpperCase();
    if (upper.length == 1) {
      final code = upper.codeUnitAt(0);
      if (code >= 0x41 && code <= 0x5A) {
        return (code, upper);
      }
      if (code >= 0x30 && code <= 0x39) {
        return (code, upper);
      }
    }
    if (RegExp(r'^F([1-9]|1[0-2])$').hasMatch(upper)) {
      final index = int.parse(upper.substring(1));
      return (0x70 + index - 1, upper);
    }
    final vk = _specialVkCodes[upper];
    if (vk != null) {
      final canonical = _canonicalKeyNames[upper] ?? token;
      return (vk, canonical);
    }
    return null;
  }

  static String _buildLabel(int modifiers, String key) {
    final parts = <String>[
      if ((modifiers & modControl) != 0) 'Ctrl',
      if ((modifiers & modAlt) != 0) 'Alt',
      if ((modifiers & modShift) != 0) 'Shift',
      if ((modifiers & modWin) != 0) 'Win',
      key,
    ];
    return parts.join('+');
  }
}

/// Configurable global hotkey actions on Windows desktop.
enum HotkeyAction {
  toggleConnection,
  rule,
  global,
  direct;

  static HotkeyAction? fromWire(String? value) {
    for (final action in HotkeyAction.values) {
      if (action.name == value) return action;
    }
    return null;
  }

  RoutingMode? get routingMode => switch (this) {
    HotkeyAction.toggleConnection => null,
    HotkeyAction.rule => RoutingMode.rule,
    HotkeyAction.global => RoutingMode.global,
    HotkeyAction.direct => RoutingMode.direct,
  };
}

/// Configurable global hotkeys for connection control and switching routing
/// modes on Windows.
class RoutingHotkeys {
  static const String defaultToggleConnection = 'Ctrl+Alt+0';
  static const String defaultRule = 'Ctrl+Alt+1';
  static const String defaultGlobal = 'Ctrl+Alt+2';
  static const String defaultDirect = 'Ctrl+Alt+3';

  String toggleConnection;
  String rule;
  String global;
  String direct;

  RoutingHotkeys({
    this.toggleConnection = defaultToggleConnection,
    this.rule = defaultRule,
    this.global = defaultGlobal,
    this.direct = defaultDirect,
  });

  factory RoutingHotkeys.fromJson(Map<String, dynamic> json) {
    return RoutingHotkeys(
      toggleConnection:
          json['toggleConnection'] as String? ?? defaultToggleConnection,
      rule: json['rule'] as String? ?? defaultRule,
      global: json['global'] as String? ?? defaultGlobal,
      direct: json['direct'] as String? ?? defaultDirect,
    );
  }

  Map<String, dynamic> toJson() => {
    'toggleConnection': toggleConnection,
    'rule': rule,
    'global': global,
    'direct': direct,
  };

  RoutingHotkeys copy() => RoutingHotkeys(
    toggleConnection: toggleConnection,
    rule: rule,
    global: global,
    direct: direct,
  );

  String forMode(RoutingMode mode) => switch (mode) {
    RoutingMode.rule => rule,
    RoutingMode.global => global,
    RoutingMode.direct => direct,
  };

  String forAction(HotkeyAction action) => switch (action) {
    HotkeyAction.toggleConnection => toggleConnection,
    HotkeyAction.rule => rule,
    HotkeyAction.global => global,
    HotkeyAction.direct => direct,
  };

  bool isEqual(RoutingHotkeys other) {
    return toggleConnection == other.toggleConnection &&
        rule == other.rule &&
        global == other.global &&
        direct == other.direct;
  }
}
