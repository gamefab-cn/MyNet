import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

void main() {
  group('HotkeySpec', () {
    test('parses valid modifier + key combinations', () {
      final spec = HotkeySpec.tryParse('ctrl + alt + 1');
      expect(spec, isNotNull);
      expect(
        spec!.modifiers,
        HotkeySpec.modControl | HotkeySpec.modAlt,
      );
      expect(spec.vkCode, 0x31);
      expect(spec.displayLabel, 'Ctrl+Alt+1');

      final f10 = HotkeySpec.tryParse('Shift+Win+f10');
      expect(f10, isNotNull);
      expect(f10!.modifiers, HotkeySpec.modShift | HotkeySpec.modWin);
      expect(f10.vkCode, 0x79);
      expect(f10.displayLabel, 'Shift+Win+F10');
    });

    test('rejects empty strings, single keys, or multiple main keys', () {
      expect(HotkeySpec.tryParse(''), isNull);
      expect(HotkeySpec.tryParse('1'), isNull);
      expect(HotkeySpec.tryParse('Ctrl'), isNull);
      expect(HotkeySpec.tryParse('Ctrl+A+B'), isNull);
    });

    test('formats hotkey combinations consistently', () {
      expect(
        HotkeySpec.format(
          ctrl: true,
          alt: true,
          shift: false,
          meta: false,
          key: '2',
        ),
        'Ctrl+Alt+2',
      );
      expect(
        HotkeySpec.format(
          ctrl: false,
          alt: false,
          shift: false,
          meta: false,
          key: '2',
        ),
        '',
      );
    });

    test('round-trips RoutingHotkeys inside AppSettings JSON', () {
      final settings = AppSettings(
        routingHotkeys: RoutingHotkeys(
          rule: 'Ctrl+Shift+R',
          global: 'Ctrl+Shift+G',
          direct: '',
        ),
      );
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.routingHotkeys.rule, 'Ctrl+Shift+R');
      expect(restored.routingHotkeys.global, 'Ctrl+Shift+G');
      expect(restored.routingHotkeys.direct, '');
    });
  });
}
