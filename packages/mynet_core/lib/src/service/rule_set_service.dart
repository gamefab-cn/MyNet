import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/rule_set.dart';

class RuleSetException implements Exception {
  final String message;
  const RuleSetException(this.message);
  @override
  String toString() => message;
}

/// Downloads and validates sing-box rule-set files into a local directory.
class RuleSetService {
  final http.Client _client;

  RuleSetService({http.Client? client}) : _client = client ?? http.Client();

  Future<RuleSetEntry> update(
    RuleSetEntry entry, {
    required Directory ruleSetsDir,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    try {
      final uri = Uri.tryParse(entry.url.trim());
      if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
        throw const RuleSetException('规则集地址必须是 http 或 https URL');
      }
      final http.Response response;
      try {
        response = await _client
            .get(uri, headers: const {'Accept': '*/*'})
            .timeout(timeout);
      } on TimeoutException {
        throw const RuleSetException('规则集下载超时');
      } on Exception catch (e) {
        throw RuleSetException('规则集下载失败：$e');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw RuleSetException('规则集服务器返回 HTTP ${response.statusCode}');
      }
      final bytes = response.bodyBytes;
      if (bytes.isEmpty || bytes.length > 64 * 1024 * 1024) {
        throw const RuleSetException('规则集文件为空或超过 64 MB');
      }
      final format = _detectFormat(entry, bytes);
      if (format == 'binary') {
        if (bytes.length < 4 ||
            bytes[0] != 0x53 ||
            bytes[1] != 0x52 ||
            bytes[2] != 0x53) {
          throw const RuleSetException('不是有效的 sing-box 二进制规则集（缺少 SRS 头）');
        }
      } else {
        try {
          final decoded = jsonDecode(utf8.decode(bytes));
          if (decoded is! Map || decoded['rules'] is! List) {
            throw const FormatException('source 规则集缺少 rules 数组');
          }
        } catch (e) {
          throw RuleSetException('规则集 JSON 无效：$e');
        }
      }
      final hash = sha256.convert(bytes).toString();
      if (entry.sha256.trim().isNotEmpty &&
          entry.sha256.trim().toLowerCase() != hash) {
        throw RuleSetException(
          '规则集 SHA-256 不匹配（期望 ${entry.sha256.trim()}，实际 $hash）',
        );
      }
      ruleSetsDir.createSync(recursive: true);
      final fileName = format == 'binary'
          ? '${entry.id}.srs'
          : '${entry.id}.json';
      final target = File(p.join(ruleSetsDir.path, fileName));
      final temp = File('${target.path}.tmp');
      temp.writeAsBytesSync(bytes, flush: true);
      if (target.existsSync()) target.deleteSync();
      temp.renameSync(target.path);
      entry
        ..format = format
        ..sha256 = hash
        ..lastUpdatedAt = DateTime.now().toUtc().toIso8601String()
        ..lastError = null;
      return entry;
    } catch (e) {
      entry.lastError = e is RuleSetException ? e.message : e.toString();
      if (e is RuleSetException) rethrow;
      throw RuleSetException('规则集处理失败：$e');
    }
  }

  String _detectFormat(RuleSetEntry entry, List<int> bytes) {
    final urlPath = Uri.parse(entry.url).path.toLowerCase();
    switch (entry.format) {
      case 'binary':
        return 'binary';
      case 'source':
        return 'source';
      default:
        if (urlPath.endsWith('.srs')) return 'binary';
        if (urlPath.endsWith('.json')) return 'source';
        if (bytes.isNotEmpty && (bytes[0] == 0x7B || bytes[0] == 0x5B)) {
          return 'source';
        }
        if (bytes.length >= 3 &&
            bytes[0] == 0x53 &&
            bytes[1] == 0x52 &&
            bytes[2] == 0x53) {
          return 'binary';
        }
        throw const RuleSetException('无法识别规则集格式，请使用 .srs 二进制或 JSON source 规则集');
    }
  }

  void close() => _client.close();
}
