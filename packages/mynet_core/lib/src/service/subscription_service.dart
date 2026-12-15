import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/import_result.dart';
import '../models/proxy_profile.dart';
import '../models/subscription.dart';
import '../parser/clash_yaml_parser.dart';

class SubscriptionException implements Exception {
  final String message;
  const SubscriptionException(this.message);
  @override
  String toString() => message;
}

class SubscriptionFetchResult {
  final List<ProxyProfile> profiles;
  final List<ImportIssue> issues;

  const SubscriptionFetchResult({required this.profiles, required this.issues});
}

class SubscriptionService {
  final http.Client _client;
  final SubscriptionContentParser _parser;

  SubscriptionService({http.Client? client, SubscriptionContentParser? parser})
    : _client = client ?? http.Client(),
      _parser = parser ?? const SubscriptionContentParser();

  Future<SubscriptionFetchResult> fetch(
    Subscription subscription, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final uri = Uri.tryParse(subscription.url.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw const SubscriptionException('订阅地址必须是 http 或 https URL');
    }
    http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {'User-Agent': subscription.userAgent, 'Accept': '*/*'},
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const SubscriptionException('订阅请求超时');
    } on Exception catch (e) {
      throw SubscriptionException('订阅下载失败：$e');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SubscriptionException('订阅服务器返回 HTTP ${response.statusCode}');
    }
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    final result = _parser.parseText(text);
    if (result.profiles.isEmpty) {
      final detail = result.issues.isEmpty
          ? ''
          : '（${result.issues.first.message}）';
      throw SubscriptionException('订阅中没有可识别的节点$detail');
    }
    return SubscriptionFetchResult(
      profiles: result.profiles,
      issues: result.issues,
    );
  }

  /// Replaces the nodes of [subscription] while keeping stable IDs and user
  /// metadata for nodes whose source identity did not change.
  List<ProxyProfile> merge(
    List<ProxyProfile> existing,
    List<ProxyProfile> fetched,
    Subscription subscription,
  ) {
    final oldByKey = <String, ProxyProfile>{};
    for (final old in existing) {
      if (old.subscriptionId == subscription.id && old.sourceKey.isNotEmpty) {
        oldByKey[old.sourceKey] = old;
      }
    }
    final seen = <String>{};
    final mergedForSubscription = <ProxyProfile>[];
    for (final item in fetched) {
      final update = item.copy(keepIdentity: false);
      update.subscriptionId = subscription.id;
      update.refreshSourceKey();
      if (!seen.add(update.sourceKey)) continue;
      final old = oldByKey[update.sourceKey];
      if (old != null) {
        update.id = old.id;
        update.favorite = old.favorite;
        update.enabled = old.enabled;
        update.createdAt = old.createdAt;
      }
      mergedForSubscription.add(update);
    }
    final others = existing
        .where((p) => p.subscriptionId != subscription.id)
        .toList();
    return [...others, ...mergedForSubscription];
  }

  void close() => _client.close();
}
