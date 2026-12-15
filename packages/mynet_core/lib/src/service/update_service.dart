import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);
  @override
  String toString() => message;
}

class UpdateManifest {
  final String version;
  final String url;
  final String sha256;
  final String notes;

  const UpdateManifest({
    required this.version,
    required this.url,
    required this.sha256,
    this.notes = '',
  });

  bool isNewerThan(String currentVersion) {
    return compareVersions(version, currentVersion) > 0;
  }

  static int compareVersions(String a, String b) {
    List<int> parse(String value) {
      final clean = value.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final core = clean.split(RegExp(r'[-+]')).first;
      final parts = core.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      while (parts.length < 4) {
        parts.add(0);
      }
      return parts;
    }

    final left = parse(a);
    final right = parse(b);
    for (var i = 0; i < 4; i++) {
      final diff = left[i].compareTo(right[i]);
      if (diff != 0) return diff;
    }
    return 0;
  }
}

class UpdateService {
  final http.Client _client;
  final bool allowInsecureHttp;

  UpdateService({http.Client? client, this.allowInsecureHttp = false})
    : _client = client ?? http.Client();

  bool _isAllowedUri(Uri? uri) {
    if (uri == null || uri.host.trim().isEmpty) return false;
    if (uri.scheme == 'https') return true;
    return allowInsecureHttp && uri.scheme == 'http';
  }

  Future<UpdateManifest> fetchManifest(String manifestUrl) async {
    final uri = Uri.tryParse(manifestUrl.trim());
    if (!_isAllowedUri(uri)) {
      throw UpdateException(
        allowInsecureHttp
            ? '更新清单地址必须是 http 或 https URL'
            : '更新清单地址必须是 https URL',
      );
    }
    final validUri = uri!;
    final http.Response response;
    try {
      response = await _client
          .get(
            validUri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'MyNet-Updater',
            },
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const UpdateException('更新清单请求超时');
    } on Exception catch (e) {
      throw UpdateException('更新清单下载失败：$e');
    }
    if (response.statusCode != 200) {
      throw UpdateException('更新清单返回 HTTP ${response.statusCode}');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (e) {
      throw UpdateException('更新清单不是有效 JSON：$e');
    }
    if (decoded is! Map) {
      throw const UpdateException('更新清单不是 JSON 对象');
    }
    final version = (decoded['version']?.toString() ?? '').trim();
    final url = (decoded['url']?.toString() ?? '').trim();
    final sha = (decoded['sha256']?.toString() ?? '').trim().toLowerCase();
    final notes = (decoded['notes']?.toString() ?? '').trim();
    if (version.isEmpty ||
        !RegExp(r'^[vV]?\d+(\.\d+){1,3}').hasMatch(version)) {
      throw const UpdateException('更新清单 version 无效');
    }
    final downloadUri = Uri.tryParse(url);
    if (!_isAllowedUri(downloadUri)) {
      throw UpdateException(
        allowInsecureHttp ? '更新清单 url 无效' : '更新清单 url 必须是有效的 https URL',
      );
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw const UpdateException('更新清单必须提供 64 位十六进制 sha256');
    }
    return UpdateManifest(
      version: version,
      url: url,
      sha256: sha,
      notes: notes,
    );
  }

  Future<File> downloadInstaller(
    UpdateManifest manifest, {
    required Directory targetDir,
    void Function(int received, int? total)? onProgress,
  }) async {
    final uri = Uri.tryParse(manifest.url.trim());
    if (!_isAllowedUri(uri)) {
      throw UpdateException(
        allowInsecureHttp ? '安装包地址无效' : '安装包地址必须是有效的 https URL',
      );
    }
    final validUri = uri!;
    targetDir.createSync(recursive: true);
    final baseName = p.basename(validUri.path);
    final isSafeExe =
        baseName.toLowerCase().endsWith('.exe') &&
        RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(baseName) &&
        !baseName.contains('..');
    final safeVersion = manifest.version
        .replaceFirst(RegExp(r'^[vV]'), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final fileName = isSafeExe ? baseName : 'MyNetSetup-$safeVersion.exe';
    final partFile = File(p.join(targetDir.path, '$fileName.part'));
    final targetFile = File(p.join(targetDir.path, fileName));
    IOSink? sink;
    try {
      final request = http.Request('GET', validUri)
        ..headers['User-Agent'] = 'MyNet-Updater';
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (streamed.statusCode != 200) {
        await streamed.stream.drain<void>();
        throw UpdateException('安装包下载返回 HTTP ${streamed.statusCode}');
      }
      if (streamed.contentLength != null &&
          streamed.contentLength! > 512 * 1024 * 1024) {
        await streamed.stream.drain<void>();
        throw const UpdateException('安装包超过 512 MB 限制');
      }
      sink = partFile.openWrite();
      final digestSink = _DigestSink();
      final hashSink = sha256.startChunkedConversion(digestSink);
      var received = 0;
      final completer = Completer<void>();
      streamed.stream.listen(
        (chunk) {
          received += chunk.length;
          if (received > 512 * 1024 * 1024) {
            completer.completeError(const UpdateException('安装包超过 512 MB 限制'));
            return;
          }
          hashSink.add(chunk);
          sink!.add(chunk);
          onProgress?.call(received, streamed.contentLength);
        },
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) {
            completer.completeError(UpdateException('安装包下载中断：$error'));
          }
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );
      await completer.future.timeout(const Duration(minutes: 10));
      hashSink.close();
      await sink.flush();
      await sink.close();
      sink = null;
      final actual = digestSink.value.toString();
      if (actual != manifest.sha256) {
        throw UpdateException(
          '安装包 SHA-256 不匹配（期望 ${manifest.sha256}，实际 $actual）',
        );
      }
      if (targetFile.existsSync()) targetFile.deleteSync();
      partFile.renameSync(targetFile.path);
      return targetFile;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (partFile.existsSync()) partFile.deleteSync();
      } catch (_) {}
      if (e is UpdateException) rethrow;
      throw UpdateException('安装包下载失败：$e');
    }
  }

  void close() => _client.close();
}

class _DigestSink implements Sink<Digest> {
  Digest? _value;
  Digest get value => _value!;
  @override
  void add(Digest data) => _value = data;
  @override
  void close() {}
}
