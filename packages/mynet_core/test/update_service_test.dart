import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mynet_core/mynet_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('compares versions', () {
    expect(UpdateManifest.compareVersions('0.2.1', '0.2.0'), greaterThan(0));
    expect(UpdateManifest.compareVersions('v0.3.0', '0.2.9'), greaterThan(0));
    expect(UpdateManifest.compareVersions('0.2.0', '0.2.0'), 0);
    expect(UpdateManifest.compareVersions('0.2.0', '0.2.1'), lessThan(0));
    expect(UpdateManifest.compareVersions('1.0', '1.0.0.0'), 0);
  });

  test('fetches and validates an update manifest', () async {
    final body = jsonEncode({
      'version': '0.3.0',
      'url': 'https://downloads.example/MyNetSetup-0.3.0.exe',
      'sha256': 'a' * 64,
      'notes': 'New features',
    });
    final service = UpdateService(
      client: MockClient((request) async {
        expect(request.headers['User-Agent'], 'MyNet-Updater');
        return http.Response(body, 200);
      }),
    );
    final manifest = await service.fetchManifest(
      'https://updates.example/update.json',
    );
    expect(manifest.version, '0.3.0');
    expect(manifest.url, endsWith('.exe'));
    expect(manifest.isNewerThan('0.2.0'), isTrue);
    service.close();
  });

  test('rejects a manifest without a pinned sha256', () async {
    final service = UpdateService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'version': '0.3.0',
            'url': 'https://downloads.example/setup.exe',
          }),
          200,
        ),
      ),
    );
    await expectLater(
      service.fetchManifest('https://updates.example/update.json'),
      throwsA(isA<UpdateException>()),
    );
    service.close();
  });

  test('downloads an installer, verifies SHA-256 and stores it', () async {
    final bytes = List<int>.generate(4096, (i) => i % 251);
    final hash = sha256.convert(bytes).toString();
    final service = UpdateService(
      client: MockClient((_) async => http.Response.bytes(bytes, 200)),
    );
    final manifest = UpdateManifest(
      version: '0.3.0',
      url: 'https://downloads.example/MyNetSetup-0.3.0.exe',
      sha256: hash,
    );
    final temp = Directory.systemTemp.createTempSync('mynet_update_test_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = await service.downloadInstaller(manifest, targetDir: temp);
    expect(file.path, p.join(temp.path, 'MyNetSetup-0.3.0.exe'));
    expect(file.readAsBytesSync(), bytes);
    expect(File('${file.path}.part').existsSync(), isFalse);
    service.close();
  });

  test('rejects a tampered installer and removes the partial file', () async {
    final bytes = utf8.encode('not the expected installer');
    final service = UpdateService(
      client: MockClient((_) async => http.Response.bytes(bytes, 200)),
    );
    final manifest = UpdateManifest(
      version: '0.3.0',
      url: 'https://downloads.example/MyNetSetup-0.3.0.exe',
      sha256: '0' * 64,
    );
    final temp = Directory.systemTemp.createTempSync('mynet_update_bad_');
    addTearDown(() => temp.deleteSync(recursive: true));
    await expectLater(
      service.downloadInstaller(manifest, targetDir: temp),
      throwsA(isA<UpdateException>()),
    );
    expect(
      temp.listSync().where(
        (e) => e.path.endsWith('.exe') || e.path.endsWith('.part'),
      ),
      isEmpty,
    );
    service.close();
  });

  test('rejects insecure HTTP manifest and installer URLs by default', () async {
    final service = UpdateService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'version': '0.3.0',
            'url': 'http://downloads.example/MyNetSetup-0.3.0.exe',
            'sha256': 'a' * 64,
          }),
          200,
        ),
      ),
    );
    await expectLater(
      service.fetchManifest('http://updates.example/update.json'),
      throwsA(isA<UpdateException>()),
    );
    await expectLater(
      service.fetchManifest('https://updates.example/update.json'),
      throwsA(isA<UpdateException>()),
    );
    final temp = Directory.systemTemp.createTempSync('mynet_update_http_');
    addTearDown(() => temp.deleteSync(recursive: true));
    await expectLater(
      service.downloadInstaller(
        UpdateManifest(
          version: '0.3.0',
          url: 'http://downloads.example/MyNetSetup-0.3.0.exe',
          sha256: 'a' * 64,
        ),
        targetDir: temp,
      ),
      throwsA(isA<UpdateException>()),
    );
    service.close();
  });

  test('allows HTTP when allowInsecureHttp is explicitly enabled', () async {
    final service = UpdateService(
      allowInsecureHttp: true,
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'version': '0.3.0',
            'url': 'http://127.0.0.1:8080/MyNetSetup-0.3.0.exe',
            'sha256': 'b' * 64,
          }),
          200,
        ),
      ),
    );
    final manifest = await service.fetchManifest(
      'http://127.0.0.1:8080/update.json',
    );
    expect(manifest.version, '0.3.0');
    service.close();
  });

  test('fetches and sorts GitHub releases and resolves checksums', () async {
    final hashOld = '1' * 64;
    final hashNew = 'a' * 64;
    final hashJson = 'b' * 64;
    final service = UpdateService(
      client: MockClient((request) async {
        final url = request.url.toString();
        if (url == UpdateService.githubReleasesApiUrl) {
          return http.Response(
            jsonEncode([
              {
                'tag_name': 'v0.1.0',
                'draft': true,
                'prerelease': false,
                'assets': [
                  {
                    'name': 'YunSuoSetup-0.1.0-windows-x64.exe',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.1.0/YunSuoSetup-0.1.0-windows-x64.exe',
                  },
                ],
              },
              {
                'tag_name': 'v0.2.0',
                'draft': false,
                'prerelease': false,
                'published_at': '2026-12-15T08:00:00Z',
                'body': 'Old release',
                'assets': [
                  {
                    'name': 'YunSuoSetup-0.2.0-windows-x64.exe',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.2.0/YunSuoSetup-0.2.0-windows-x64.exe',
                  },
                  {
                    'name': 'YunSuoSetup-0.2.0-windows-x64.exe.sha256',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.2.0/YunSuoSetup-0.2.0-windows-x64.exe.sha256',
                  },
                ],
              },
              {
                'tag_name': 'v0.3.0',
                'draft': false,
                'prerelease': false,
                'published_at': '2026-12-16T08:00:00Z',
                'body': 'New release',
                'assets': [
                  {
                    'name': 'YunSuoSetup-0.3.0-windows-x64.exe',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.3.0/YunSuoSetup-0.3.0-windows-x64.exe',
                    'digest': 'sha256:$hashNew',
                    'size': 50000000,
                  },
                ],
              },
              {
                'tag_name': 'v0.2.5-beta.1',
                'draft': false,
                'prerelease': true,
                'published_at': '2026-12-15T12:00:00Z',
                'assets': [
                  {
                    'name': 'YunSuoSetup-0.2.5-windows-x64.exe',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.2.5-beta.1/YunSuoSetup-0.2.5-windows-x64.exe',
                  },
                  {
                    'name': 'update.json',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.2.5-beta.1/update.json',
                  },
                ],
              },
            ]),
            200,
          );
        }
        if (url.endsWith('.sha256')) {
          return http.Response(
            '$hashOld  YunSuoSetup-0.2.0-windows-x64.exe\n',
            200,
          );
        }
        if (url.endsWith('update.json')) {
          return http.Response(
            jsonEncode({
              'version': '0.2.5',
              'url':
                  'https://github.com/gamefab-cn/MyNet/releases/download/v0.2.5-beta.1/YunSuoSetup-0.2.5-windows-x64.exe',
              'sha256': hashJson,
              'notes': 'Manifest notes',
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      }),
    );

    final releases = await service.fetchGitHubReleases();
    expect(releases.map((r) => r.version).toList(), [
      '0.3.0',
      '0.2.5-beta.1',
      '0.2.0',
    ]);
    expect(releases[0].sha256, hashNew);
    expect(releases[1].prerelease, isTrue);

    final resolvedSidecar = await service.resolveChecksum(releases[2]);
    expect(resolvedSidecar.sha256, hashOld);

    final resolvedJson = await service.resolveChecksum(releases[1]);
    expect(resolvedJson.sha256, hashJson);
    expect(resolvedJson.notes, 'Manifest notes');
    service.close();
  });

  test('selects arm64 APK and sidecar sha256 for Android platform', () async {
    final apkHash = 'c' * 64;
    final service = UpdateService(
      client: MockClient((request) async {
        final url = request.url.toString();
        if (url == UpdateService.githubReleasesApiUrl) {
          return http.Response(
            jsonEncode([
              {
                'tag_name': 'v0.3.0',
                'draft': false,
                'prerelease': false,
                'assets': [
                  {
                    'name': 'YunSuoSetup-0.3.0-windows-x64.exe',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.3.0/YunSuoSetup-0.3.0-windows-x64.exe',
                  },
                  {
                    'name': 'YunSuo-0.3.0-android-armeabi-v7a.apk',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.3.0/YunSuo-0.3.0-android-armeabi-v7a.apk',
                  },
                  {
                    'name': 'YunSuo-0.3.0-android-arm64-v8a.apk',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.3.0/YunSuo-0.3.0-android-arm64-v8a.apk',
                  },
                  {
                    'name': 'YunSuo-0.3.0-android-arm64-v8a.apk.sha256',
                    'browser_download_url':
                        'https://github.com/gamefab-cn/MyNet/releases/download/v0.3.0/YunSuo-0.3.0-android-arm64-v8a.apk.sha256',
                  },
                ],
              },
            ]),
            200,
          );
        }
        if (url.endsWith('.apk.sha256')) {
          return http.Response(
            '$apkHash  YunSuo-0.3.0-android-arm64-v8a.apk\n',
            200,
          );
        }
        return http.Response('not found', 404);
      }),
    );

    final releases = await service.fetchGitHubReleases(
      platform: UpdatePlatform.android,
    );
    expect(releases, hasLength(1));
    expect(releases.single.url, endsWith('arm64-v8a.apk'));
    final resolved = await service.resolveChecksum(releases.single);
    expect(resolved.sha256, apkHash);
    service.close();
  });
}
