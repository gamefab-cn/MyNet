import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'fetches and parses a base64 subscription with the configured UA',
    () async {
      String? seenUa;
      final client = MockClient((request) async {
        seenUa = request.headers['User-Agent'];
        expect(request.url.toString(), 'https://example.com/sub?token=abc');
        final body = base64.encode(
          utf8.encode(
            'vless://uuid@example.com:443?security=tls&sni=example.com#One\n'
            'trojan://pass@example.net:443?sni=example.net#Two\n',
          ),
        );
        return http.Response(body, 200);
      });
      final service = SubscriptionService(client: client);
      final subscription = Subscription(
        name: 'Test',
        url: 'https://example.com/sub?token=abc',
        userAgent: 'MyNetTest/1.0',
      );
      final result = await service.fetch(subscription);
      expect(seenUa, 'MyNetTest/1.0');
      expect(result.profiles, hasLength(2));
      expect(result.issues, isEmpty);
      service.close();
    },
  );

  test('maps HTTP failures and empty subscriptions to errors', () async {
    final failing = SubscriptionService(
      client: MockClient((_) async => http.Response('nope', 503)),
    );
    final sub = Subscription(name: 'x', url: 'https://example.com/sub');
    await expectLater(
      failing.fetch(sub),
      throwsA(isA<SubscriptionException>()),
    );
    failing.close();

    final empty = SubscriptionService(
      client: MockClient(
        (_) async => http.Response('aHR0cHM6Ly9leGFtcGxlLmNvbQ==', 200),
      ),
    );
    await expectLater(empty.fetch(sub), throwsA(isA<SubscriptionException>()));
    empty.close();
  });

  test('merge preserves IDs and user metadata, removes stale nodes and keeps others', () {
    const parser = ShareLinkParser();
    final existingOne =
        parser
            .parseText(
              'vless://uuid@example.com:443?security=tls&sni=example.com#Old',
            )
            .profiles
            .single
          ..subscriptionId = 'sub-1'
          ..favorite = true
          ..enabled = false
          ..refreshSourceKey();
    final stale =
        parser
            .parseText(
              'trojan://pass@stale.example.com:443?sni=stale.example.com#Stale',
            )
            .profiles
            .single
          ..subscriptionId = 'sub-1'
          ..refreshSourceKey();
    final manual =
        parser
            .parseText(
              'ss://YWVzLTEyOC1nY206cGFzcw==@manual.example.com:8388#Manual',
            )
            .profiles
            .single
          ..refreshSourceKey();
    final fetched = parser
        .parseText(
          'vless://uuid@example.com:443?security=tls&sni=example.com#New\n'
          'tuic://uuid:pass@tuic.example.com:443?sni=tuic.example.com#TUIC\n',
        )
        .profiles;
    final service = SubscriptionService();
    final sub = Subscription(id: 'sub-1', name: 's', url: 'https://e.com/s');
    final merged = service.merge([existingOne, stale, manual], fetched, sub);

    expect(merged.where((p) => p.subscriptionId == 'sub-1'), hasLength(2));
    final updatedOne = merged.firstWhere((p) => p.server == 'example.com');
    expect(updatedOne.id, existingOne.id);
    expect(updatedOne.name, 'New');
    expect(updatedOne.favorite, isTrue);
    expect(updatedOne.enabled, isFalse);
    expect(merged.any((p) => p.server == 'stale.example.com'), isFalse);
    expect(merged.any((p) => p.id == manual.id), isTrue);
    expect(merged.last.name, 'TUIC');
    service.close();
  });
}
