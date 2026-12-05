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
  });
}
