import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catchme_proxy/core/updater/app_updater.dart';

void main() {
  group('AppUpdater 版本对比与清单解析测试', () {
    test('应正确对比 Semver 版本号（含 v 前缀、多位数与预发布标签）', () {
      expect(AppUpdater.isNewerVersion('1.0.7', '1.0.6'), isTrue);
      expect(AppUpdater.isNewerVersion('v1.0.10', '1.0.9'), isTrue);
      expect(AppUpdater.isNewerVersion('v1.1.0', '1.0.99'), isTrue);
      expect(AppUpdater.isNewerVersion('2.0.0', '1.9.9'), isTrue);
      expect(AppUpdater.isNewerVersion('1.0.6', 'v1.0.6+6'), isFalse);
      expect(AppUpdater.isNewerVersion('1.0.5', '1.0.6'), isFalse);
      expect(AppUpdater.isNewerVersion('1.0.7', '1.0.7-beta.1'), isTrue);
      expect(AppUpdater.isNewerVersion('1.0.7-beta.1', '1.0.7'), isFalse);
    });

    test('应正确解析 latest.json 清单并匹配各平台安装包与回退策略', () {
      final manifest = UpdateManifest.fromManifestJson({
        'version': 'v1.0.7',
        'tag': 'v1.0.7',
        'publishedAt': '2026-12-05T04:00:00Z',
        'forceUpdate': true,
        'notes': '- 修复若干已知问题\n- 新增应用内自动更新',
        'releasePageUrl': 'https://github.com/dachengxiaoai/catchme_proxy_releases/releases/tag/v1.0.7',
        'platforms': {
          'windows': {
            'fileName': 'CatchMeProxy-Windows-x64.zip',
            'url': 'https://example.com/CatchMeProxy-Windows-x64.zip',
            'sha256': 'ABCDEF1234',
            'size': 25165824,
          },
          'android_arm64': {
            'fileName': 'app-arm64-v8a-release.apk',
            'url': 'https://example.com/app-arm64-v8a-release.apk',
            'sha256': '987654fedcba',
            'size': 31457280,
          },
        },
      });

      expect(manifest.version, '1.0.7');
      expect(manifest.forceUpdate, isTrue);
      expect(manifest.assetForPlatform('windows')?.sha256, 'abcdef1234');
      expect(manifest.assetForPlatform('android_arm64')?.fileName, 'app-arm64-v8a-release.apk');
      expect(manifest.assetForPlatform('android_arm32')?.fileName, 'app-arm64-v8a-release.apk');
      expect(manifest.assetForPlatform('ios'), isNull);
    });

    test('应正确从 GitHub Releases API JSON 回退解析四端产物', () {
      final manifest = UpdateManifest.fromGithubReleaseJson({
        'tag_name': 'v1.0.8',
        'published_at': '2026-12-06T00:00:00Z',
        'html_url': 'https://github.com/dachengxiaoai/catchme_proxy_releases/releases/tag/v1.0.8',
        'body': '新增自动更新回退解析',
        'assets': [
          {
            'name': 'CatchMeProxy-Windows-x64.zip',
            'browser_download_url': 'https://example.com/win.zip',
            'size': 1024,
            'digest': 'sha256:112233AABB',
          },
          {
            'name': 'CatchMeProxy-macOS.zip',
            'browser_download_url': 'https://example.com/mac.zip',
            'size': 2048,
          },
          {
            'name': 'app-arm64-v8a-release.apk',
            'browser_download_url': 'https://example.com/arm64.apk',
            'size': 3072,
          },
          {
            'name': 'app-armeabi-v7a-release.apk',
            'browser_download_url': 'https://example.com/arm32.apk',
            'size': 4096,
          },
          {
            'name': 'CatchMeProxy-iOS-Unsigned.ipa',
            'browser_download_url': 'https://example.com/app.ipa',
            'size': 5120,
          },
        ],
      });

      expect(manifest.version, '1.0.8');
      expect(manifest.assetForPlatform('windows')?.sha256, '112233aabb');
      expect(manifest.assetForPlatform('macos')?.url, 'https://example.com/mac.zip');
      expect(manifest.assetForPlatform('android_arm64')?.url, 'https://example.com/arm64.apk');
      expect(manifest.assetForPlatform('android_arm32')?.url, 'https://example.com/arm32.apk');
      expect(manifest.assetForPlatform('ios')?.url, 'https://example.com/app.ipa');
    });

    test('应正确映射 Android ABI 至更新平台标识', () {
      expect(AppUpdater.mapAndroidAbiToPlatformKey('arm64-v8a'), 'android_arm64');
      expect(AppUpdater.mapAndroidAbiToPlatformKey('armeabi-v7a'), 'android_arm32');
      expect(AppUpdater.mapAndroidAbiToPlatformKey('x86_64'), 'android_x86_64');
      expect(AppUpdater.mapAndroidAbiToPlatformKey(null), 'android_arm64');
    });

    test('downloadUpdatePackage 应支持多线程分片并发下载并精确通过 SHA-256 校验', () async {
      final payload = Uint8List.fromList(List<int>.generate(128 * 1024, (i) => (i * 31 + 7) & 0xFF));
      final expectedHash = sha256.convert(payload).toString();
      var rangeRequestCount = 0;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
        if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
          rangeRequestCount++;
          final parts = rangeHeader.substring(6).split('-');
          final start = int.parse(parts[0]);
          final end = parts[1].isNotEmpty ? int.parse(parts[1]) : payload.length - 1;
          final slice = payload.sublist(start, end + 1);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/${payload.length}',
          );
          req.response.headers.contentLength = slice.length;
          req.response.add(slice);
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentLength = payload.length;
          req.response.add(payload);
        }
        await req.response.close();
      });

      File? downloaded;
      try {
        downloaded = await AppUpdater.downloadUpdatePackage(
          asset: PlatformAsset(
            url: 'http://127.0.0.1:${server.port}/test_parallel_pkg.bin',
            fileName: 'test_parallel_pkg.bin',
            sha256: expectedHash,
            size: payload.length,
          ),
          concurrency: 4,
          minParallelBytes: 64 * 1024,
        );

        expect(await downloaded.exists(), isTrue);
        expect(await downloaded.readAsBytes(), payload);
        // 1 次 probe + 4 个并发分片 = 5 次 Range 请求
        expect(rangeRequestCount, greaterThanOrEqualTo(5));
        for (var i = 0; i < 4; i++) {
          expect(await File('${downloaded.path}.part.$i').exists(), isFalse);
        }
      } finally {
        if (downloaded != null && await downloaded.exists()) {
          await downloaded.delete();
        }
        await server.close(force: true);
      }
    });

    test('downloadUpdatePackage 应支持基于已保存分片与元数据的断点续传', () async {
      final payload = List<int>.generate(128 * 1024, (i) => (i * 7 + 13) & 0xff);
      final expectedHash = sha256.convert(payload).toString();
      final requestedRanges = <String>[];

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
        if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
          if (rangeHeader != 'bytes=0-0') {
            requestedRanges.add(rangeHeader);
          }
          final parts = rangeHeader.substring('bytes='.length).split('-');
          final start = int.parse(parts[0]);
          final end = parts[1].isNotEmpty ? int.parse(parts[1]) : (payload.length - 1);
          final slice = payload.sublist(start, end + 1);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/${payload.length}',
          );
          req.response.headers.contentLength = slice.length;
          req.response.add(slice);
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentLength = payload.length;
          req.response.add(payload);
        }
        await req.response.close();
      });

      final tempUpdateDir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}catchme_proxy_update');
      if (!await tempUpdateDir.exists()) {
        await tempUpdateDir.create(recursive: true);
      }
      final basePath = '${tempUpdateDir.path}${Platform.pathSeparator}test_resume_pkg.bin';
      final preSeededChunk0 = File('$basePath.part.0');
      final preSeededChunk1 = File('$basePath.part.1');
      final preSeededMeta = File('$basePath.meta.json');
      final finalTarget = File(basePath);

      try {
        if (await finalTarget.exists()) await finalTarget.delete();
        // 预先写入分片 0 的前 32KB 及断点元数据，模拟中途暂停/断网后的断点状态
        await preSeededChunk0.writeAsBytes(payload.sublist(0, 32 * 1024), flush: true);
        if (await preSeededChunk1.exists()) await preSeededChunk1.delete();
        await preSeededMeta.writeAsString(
          jsonEncode({
            'totalBytes': payload.length,
            'sha256': expectedHash,
            'workerCount': 2,
          }),
          flush: true,
        );

        int? firstReportedBytes;
        final downloaded = await AppUpdater.downloadUpdatePackage(
          asset: PlatformAsset(
            url: 'http://127.0.0.1:${server.port}/test_resume_pkg.bin',
            fileName: 'test_resume_pkg.bin',
            sha256: expectedHash,
            size: payload.length,
          ),
          concurrency: 2,
          minParallelBytes: 64 * 1024,
          onProgress: (received, total) {
            firstReportedBytes ??= received;
          },
        );

        expect(firstReportedBytes, greaterThanOrEqualTo(32 * 1024));
        expect(requestedRanges.contains('bytes=32768-65535'), isTrue);
        expect(requestedRanges.contains('bytes=0-65535'), isFalse);
        expect(await downloaded.readAsBytes(), payload);
        expect(await preSeededMeta.exists(), isFalse);
      } finally {
        for (final f in [preSeededChunk0, preSeededChunk1, preSeededMeta, finalTarget]) {
          if (await f.exists()) {
            await f.delete();
          }
        }
        await server.close(force: true);
      }
    });

    test('launchDetachedWindowsPowerShellScript 在 Windows 上应成功脱离父进程执行更新脚本', () async {
      if (!Platform.isWindows) return;

      final stamp = DateTime.now().millisecondsSinceEpoch;
      final psFile = File('${Directory.systemTemp.path}${Platform.pathSeparator}catchme_test_launch_$stamp.ps1');
      final outFile = File('${Directory.systemTemp.path}${Platform.pathSeparator}catchme_test_launch_$stamp.out');
      File? vbsFile;

      try {
        final escapedOut = outFile.path.replaceAll("'", "''");
        await psFile.writeAsBytes(
          [0xEF, 0xBB, 0xBF, ...utf8.encode("[System.IO.File]::WriteAllText('$escapedOut', 'DETACHED_LAUNCH_OK')\r\n")],
          flush: true,
        );

        vbsFile = await AppUpdater.launchDetachedWindowsPowerShellScript(psFile);

        var found = false;
        for (var i = 0; i < 50; i++) {
          if (await outFile.exists()) {
            found = true;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }

        expect(found, isTrue);
        expect((await outFile.readAsString()).trim(), 'DETACHED_LAUNCH_OK');
      } finally {
        for (final f in [psFile, outFile, if (vbsFile != null) vbsFile]) {
          if (await f.exists()) {
            try {
              await f.delete();
            } catch (_) {}
          }
        }
      }
    });
  });
}
