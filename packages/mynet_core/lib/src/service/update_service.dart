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

enum UpdatePlatform { windows, android }

class UpdateManifest {
  final String version;
  final String url;
  final String sha256;
  final String notes;
  final String tagName;
  final String publishedAt;
  final bool prerelease;
  final String sha256AssetUrl;
  final String manifestAssetUrl;
  final int? sizeBytes;

  const UpdateManifest({
    required this.version,
    required this.url,
    required this.sha256,
    this.notes = '',
    this.tagName = '',
    this.publishedAt = '',
    this.prerelease = false,
    this.sha256AssetUrl = '',
    this.manifestAssetUrl = '',
    this.sizeBytes,
  });

  UpdateManifest copyWith({
    String? version,
    String? url,
    String? sha256,
    String? notes,
  }) {
    return UpdateManifest(
      version: version ?? this.version,
      url: url ?? this.url,
      sha256: sha256 ?? this.sha256,
      notes: notes ?? this.notes,
      tagName: tagName,
      publishedAt: publishedAt,
      prerelease: prerelease,
      sha256AssetUrl: sha256AssetUrl,
      manifestAssetUrl: manifestAssetUrl,
      sizeBytes: sizeBytes,
    );
  }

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
  static const String githubRepo = 'gamefab-cn/MyNet';
  static const String githubReleasesApiUrl =
      'https://api.github.com/repos/$githubRepo/releases?per_page=20';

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

  /// Fetches available releases for the target platform from the hardcoded
  /// GitHub repository.
  Future<List<UpdateManifest>> fetchGitHubReleases({
    String apiUrl = githubReleasesApiUrl,
    UpdatePlatform? platform,
  }) async {
    final targetPlatform =
        platform ??
        (Platform.isAndroid ? UpdatePlatform.android : UpdatePlatform.windows);
    final uri = Uri.tryParse(apiUrl.trim());
    if (!_isAllowedUri(uri)) {
      throw UpdateException(
        allowInsecureHttp
            ? 'GitHub Releases 地址无效'
            : 'GitHub Releases 地址必须是 https URL',
      );
    }
    final http.Response response;
    try {
      response = await _client
          .get(
            uri!,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'YunSuo-Updater',
            },
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const UpdateException('获取 GitHub 版本列表超时');
    } on Exception catch (e) {
      throw UpdateException('获取 GitHub 版本列表失败：$e');
    }
    if (response.statusCode != 200) {
      throw UpdateException('GitHub Releases 返回 HTTP ${response.statusCode}');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (e) {
      throw UpdateException('GitHub Releases 响应不是有效 JSON：$e');
    }
    if (decoded is! List) {
      throw const UpdateException('GitHub Releases 响应格式无效');
    }

    final releases = <UpdateManifest>[];
    for (final raw in decoded) {
      if (raw is! Map) continue;
      if (raw['draft'] == true) continue;
      final tagName = (raw['tag_name']?.toString() ?? '').trim();
      final version = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      if (version.isEmpty || !RegExp(r'^\d+(\.\d+){1,3}').hasMatch(version)) {
        continue;
      }
      final assetsRaw = raw['assets'];
      if (assetsRaw is! List || assetsRaw.isEmpty) continue;
      final assets = assetsRaw
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();

      final installer = _pickAssetForPlatform(assets, targetPlatform);
      if (installer == null) continue;

      final installerName = (installer['name']?.toString() ?? '').trim();
      final installerUrl =
          (installer['browser_download_url']?.toString() ?? '').trim();
      var sha256Hex = '';
      final digest = (installer['digest']?.toString() ?? '').trim();
      if (digest.toLowerCase().startsWith('sha256:')) {
        final candidate = digest.substring('sha256:'.length).toLowerCase();
        if (RegExp(r'^[0-9a-f]{64}$').hasMatch(candidate)) {
          sha256Hex = candidate;
        }
      }

      var sha256AssetUrl = '';
      var manifestAssetUrl = '';
      for (final asset in assets) {
        final name = (asset['name']?.toString() ?? '').trim();
        final url = (asset['browser_download_url']?.toString() ?? '').trim();
        if (!_isAllowedUri(Uri.tryParse(url))) continue;
        if (name.toLowerCase() == '${installerName.toLowerCase()}.sha256') {
          sha256AssetUrl = url;
        } else if (name.toLowerCase() == 'update.json') {
          manifestAssetUrl = url;
        }
      }

      releases.add(
        UpdateManifest(
          version: version,
          url: installerUrl,
          sha256: sha256Hex,
          notes: (raw['body']?.toString() ?? '').trim(),
          tagName: tagName,
          publishedAt: (raw['published_at']?.toString() ?? '').trim(),
          prerelease: raw['prerelease'] == true,
          sha256AssetUrl: sha256AssetUrl,
          manifestAssetUrl: manifestAssetUrl,
          sizeBytes: (installer['size'] as num?)?.toInt(),
        ),
      );
    }

    releases.sort(
      (a, b) => UpdateManifest.compareVersions(b.version, a.version),
    );
    return releases;
  }

  /// Ensures [manifest] has a valid 64-hex SHA-256 digest by fetching sidecar
  /// `.sha256` or `update.json` release assets if needed.
  Future<UpdateManifest> resolveChecksum(UpdateManifest manifest) async {
    if (RegExp(r'^[0-9a-f]{64}$').hasMatch(manifest.sha256.toLowerCase())) {
      return manifest.copyWith(sha256: manifest.sha256.toLowerCase());
    }
    if (manifest.sha256AssetUrl.isNotEmpty) {
      final uri = Uri.tryParse(manifest.sha256AssetUrl);
      if (_isAllowedUri(uri)) {
        try {
          final response = await _client
              .get(uri!, headers: const {'User-Agent': 'YunSuo-Updater'})
              .timeout(const Duration(seconds: 20));
          if (response.statusCode == 200) {
            final text = utf8.decode(response.bodyBytes);
            final match = RegExp(r'\b([0-9a-fA-F]{64})\b').firstMatch(text);
            if (match != null) {
              return manifest.copyWith(sha256: match.group(1)!.toLowerCase());
            }
          }
        } catch (_) {
          // Fall through to update.json fallback.
        }
      }
    }
    if (manifest.manifestAssetUrl.isNotEmpty) {
      final resolved = await fetchManifest(manifest.manifestAssetUrl);
      return manifest.copyWith(
        sha256: resolved.sha256,
        notes: manifest.notes.isEmpty ? resolved.notes : manifest.notes,
      );
    }
    throw const UpdateException('该版本缺少 SHA-256 校验文件，无法安全下载');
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
    final lowerName = baseName.toLowerCase();
    final isSafePackage =
        (lowerName.endsWith('.exe') || lowerName.endsWith('.apk')) &&
        RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(baseName) &&
        !baseName.contains('..');
    final safeVersion = manifest.version
        .replaceFirst(RegExp(r'^[vV]'), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final fallbackExt = lowerName.endsWith('.apk') ? 'apk' : 'exe';
    final fileName = isSafePackage
        ? baseName
        : (fallbackExt == 'apk'
              ? 'YunSuo-$safeVersion-android.apk'
              : 'YunSuoSetup-$safeVersion.exe');
    final partFile = File(p.join(targetDir.path, '$fileName.part'));
    final targetFile = File(p.join(targetDir.path, fileName));
    IOSink? sink;
    try {
      final request = http.Request('GET', validUri)
        ..headers['User-Agent'] = 'YunSuo-Updater';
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

  Map<String, dynamic>? _pickAssetForPlatform(
    List<Map<String, dynamic>> assets,
    UpdatePlatform platform,
  ) {
    if (platform == UpdatePlatform.android) {
      Map<String, dynamic>? arm64;
      Map<String, dynamic>? universal;
      Map<String, dynamic>? fallback;
      for (final asset in assets) {
        final name = (asset['name']?.toString() ?? '').toLowerCase();
        final url = (asset['browser_download_url']?.toString() ?? '').trim();
        if (!name.endsWith('.apk') || !_isAllowedUri(Uri.tryParse(url))) {
          continue;
        }
        if (name.contains('arm64')) {
          arm64 ??= asset;
        } else if (name.contains('universal')) {
          universal ??= asset;
        } else {
          fallback ??= asset;
        }
      }
      return arm64 ?? universal ?? fallback;
    }

    Map<String, dynamic>? fallback;
    for (final asset in assets) {
      final name = (asset['name']?.toString() ?? '').toLowerCase();
      final url = (asset['browser_download_url']?.toString() ?? '').trim();
      if (!name.endsWith('.exe') || !_isAllowedUri(Uri.tryParse(url))) {
        continue;
      }
      if (name.contains('setup') || name.contains('安装')) {
        return asset;
      }
      fallback ??= asset;
    }
    return fallback;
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
