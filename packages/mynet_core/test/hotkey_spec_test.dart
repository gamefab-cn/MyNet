import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

void main() {
  group('HotkeySpec & RoutingHotkeys', () {
    test('parses HotkeyAction wire names and maps routingMode', () {
      expect(
        HotkeyAction.fromWire('toggleConnection'),
        HotkeyAction.toggleConnection,
      );
      expect(HotkeyAction.toggleConnection.routingMode, isNull);
      expect(HotkeyAction.fromWire('rule')?.routingMode, RoutingMode.rule);
      expect(HotkeyAction.fromWire('global')?.routingMode, RoutingMode.global);
      expect(HotkeyAction.fromWire('direct')?.routingMode, RoutingMode.direct);
      expect(HotkeyAction.fromWire('unknown'), isNull);
    });

    test('RoutingHotkeys defaults, JSON round-trip and legacy fallback', () {
      final defaults = RoutingHotkeys();
      expect(defaults.toggleConnection, 'Ctrl+Alt+0');
      expect(defaults.rule, 'Ctrl+Alt+1');
      expect(defaults.global, 'Ctrl+Alt+2');
      expect(defaults.direct, 'Ctrl+Alt+3');

      final roundTrip = RoutingHotkeys.fromJson(defaults.toJson());
      expect(roundTrip.isEqual(defaults), isTrue);

      final legacy = RoutingHotkeys.fromJson({
        'rule': 'Ctrl+Shift+R',
        'global': 'Ctrl+Shift+G',
        'direct': '',
      });
      expect(legacy.toggleConnection, RoutingHotkeys.defaultToggleConnection);
      expect(legacy.forAction(HotkeyAction.rule), 'Ctrl+Shift+R');
      expect(legacy.forAction(HotkeyAction.direct), '');
    });
  });
}
