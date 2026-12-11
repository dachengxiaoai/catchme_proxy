import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;
import '../storage/app_file_helper.dart';

/// 应用版本与公开更新源配置（方案 A：源码留在私有仓库，安装包与 latest.json 托管在公开仓库）
class AppVersionInfo {
  static const String currentVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.1.1',
  );

  static const String defaultReleaseRepo = String.fromEnvironment(
    'UPDATE_REPO',
    defaultValue: 'dachengxiaoai/catchme_proxy_releases',
  );

  static String get defaultManifestUrl =>
      'https://github.com/$defaultReleaseRepo/releases/latest/download/latest.json';

  static String get defaultReleasesApiUrl =>
      'https://api.github.com/repos/$defaultReleaseRepo/releases/latest';

  static String get defaultReleasesPageUrl =>
      'https://github.com/$defaultReleaseRepo/releases/latest';
}

class PlatformAsset {
  final String url;
  final String sha256;
  final int size;
  final String fileName;

  const PlatformAsset({
    required this.url,
    this.sha256 = '',
    this.size = 0,
    required this.fileName,
  });

  factory PlatformAsset.fromJson(Map<String, dynamic> json) {
    final url = (json['url'] ?? '').toString().trim();
    final rawName = (json['fileName'] ?? json['name'] ?? '').toString().trim();
    final derivedName = rawName.isNotEmpty
        ? rawName
        : (Uri.tryParse(url)?.pathSegments.lastOrNull ?? 'update_package');
    return PlatformAsset(
      url: url,
      sha256: (json['sha256'] ?? '').toString().trim().toLowerCase(),
      size: (json['size'] as num?)?.toInt() ?? 0,
      fileName: derivedName,
    );
  }
}

class UpdateManifest {
  final String version;
  final String tag;
  final String publishedAt;
  final bool forceUpdate;
  final String notes;
  final String releasePageUrl;
  final Map<String, PlatformAsset> platforms;

  const UpdateManifest({
    required this.version,
    required this.tag,
    this.publishedAt = '',
    this.forceUpdate = false,
    this.notes = '',
    required this.releasePageUrl,
    this.platforms = const {},
  });

  factory UpdateManifest.fromManifestJson(Map<String, dynamic> json) {
    final rawPlatforms = json['platforms'] as Map<String, dynamic>? ?? const {};
    final parsedPlatforms = <String, PlatformAsset>{};
    for (final entry in rawPlatforms.entries) {
      if (entry.value is Map<String, dynamic>) {
        final asset = PlatformAsset.fromJson(entry.value as Map<String, dynamic>);
        if (asset.url.isNotEmpty) {
          parsedPlatforms[entry.key] = asset;
        }
      }
    }
    final rawVersion = (json['version'] ?? json['tag'] ?? '').toString().trim();
    final cleanVersion = AppUpdater.normalizeVersion(rawVersion);
    final rawTag = (json['tag'] ?? 'v$cleanVersion').toString().trim();
    return UpdateManifest(
      version: cleanVersion,
      tag: rawTag,
      publishedAt: (json['publishedAt'] ?? '').toString().trim(),
      forceUpdate: json['forceUpdate'] == true,
      notes: (json['notes'] ?? '').toString().trim(),
      releasePageUrl: (json['releasePageUrl'] ?? AppVersionInfo.defaultReleasesPageUrl).toString().trim(),
      platforms: parsedPlatforms,
    );
  }

  /// 兼容无 latest.json 时的 GitHub Releases API 响应回退解析
  factory UpdateManifest.fromGithubReleaseJson(Map<String, dynamic> json) {
    final rawTag = (json['tag_name'] ?? '').toString().trim();
    final cleanVersion = AppUpdater.normalizeVersion(rawTag);
    final assetsRaw = json['assets'] as List<dynamic>? ?? const [];
    final parsedPlatforms = <String, PlatformAsset>{};

    for (final item in assetsRaw) {
      if (item is! Map<String, dynamic>) continue;
      final name = (item['name'] ?? '').toString().trim();
      final lower = name.toLowerCase();
      final url = (item['browser_download_url'] ?? '').toString().trim();
      if (name.isEmpty || url.isEmpty) continue;

      final digestRaw = (item['digest'] ?? '').toString().trim().toLowerCase();
      final sha256Value = digestRaw.startsWith('sha256:') ? digestRaw.substring(7) : digestRaw;
      final asset = PlatformAsset(
        url: url,
        sha256: sha256Value,
        size: (item['size'] as num?)?.toInt() ?? 0,
        fileName: name,
      );

      if (lower.endsWith('.zip') && lower.contains('windows')) {
        parsedPlatforms['windows'] = asset;
      } else if (lower.endsWith('.zip') && lower.contains('macos')) {
        parsedPlatforms['macos'] = asset;
      } else if (lower.endsWith('.apk') && lower.contains('arm64-v8a')) {
        parsedPlatforms['android_arm64'] = asset;
      } else if (lower.endsWith('.apk') && lower.contains('armeabi-v7a')) {
        parsedPlatforms['android_arm32'] = asset;
      } else if (lower.endsWith('.apk') && lower.contains('x86_64')) {
        parsedPlatforms['android_x86_64'] = asset;
      } else if (lower.endsWith('.apk') && !parsedPlatforms.containsKey('android')) {
        parsedPlatforms['android'] = asset;
      } else if (lower.endsWith('.ipa')) {
        parsedPlatforms['ios'] = asset;
      }
    }

    return UpdateManifest(
      version: cleanVersion,
      tag: rawTag.isNotEmpty ? rawTag : 'v$cleanVersion',
      publishedAt: (json['published_at'] ?? '').toString().trim(),
      forceUpdate: false,
      notes: (json['body'] ?? '').toString().trim(),
      releasePageUrl: (json['html_url'] ?? AppVersionInfo.defaultReleasesPageUrl).toString().trim(),
      platforms: parsedPlatforms,
    );
  }

  PlatformAsset? assetForPlatform(String platformKey) {
    final direct = platforms[platformKey];
    if (direct != null) return direct;
    if (platformKey.startsWith('android')) {
      return platforms['android_arm64'] ?? platforms['android'];
    }
    return null;
  }
}

class UpdateCheckResult {
  final bool hasUpdate;
  final String currentVersion;
  final UpdateManifest? manifest;
  final PlatformAsset? platformAsset;
  final String platformKey;
  final String? error;

  const UpdateCheckResult({
    required this.hasUpdate,
    required this.currentVersion,
    this.manifest,
    this.platformAsset,
    required this.platformKey,
    this.error,
  });
}

class UpdateCancelToken {
  bool cancelled = false;

  void cancel() {
    cancelled = true;
  }
}

class UpdateInstallOutcome {
  final bool launched;
  final bool needsAndroidInstallPermission;
  final String message;

  const UpdateInstallOutcome({
    required this.launched,
    this.needsAndroidInstallPermission = false,
    required this.message,
  });
}

class _DigestAccumulator implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

class AppUpdater {
  static const MethodChannel _nativeChannel = MethodChannel('com.catchme.proxy/vpn');
  static const MethodChannel _windowChannel = MethodChannel('com.catchme.proxy/window');

  /// 去除版本号前缀 `v`/`V` 及 `+build` 构建号
  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx != -1) {
      v = v.substring(0, plusIdx);
    }
    return v.trim();
  }

  /// Semver 比较：a > b 返回 1，a < b 返回 -1，相等返回 0
  static int compareVersions(String a, String b) {
    final normA = normalizeVersion(a);
    final normB = normalizeVersion(b);
    if (normA == normB) return 0;

    final splitA = normA.split('-');
    final splitB = normB.split('-');
    final coreA = splitA.first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final coreB = splitB.first.split('.').map((e) => int.tryParse(e) ?? 0).toList();

    final maxLen = coreA.length > coreB.length ? coreA.length : coreB.length;
    for (var i = 0; i < maxLen; i++) {
      final numA = i < coreA.length ? coreA[i] : 0;
      final numB = i < coreB.length ? coreB[i] : 0;
      if (numA != numB) return numA > numB ? 1 : -1;
    }

    final preA = splitA.length > 1 ? splitA.sublist(1).join('-') : '';
    final preB = splitB.length > 1 ? splitB.sublist(1).join('-') : '';
    if (preA.isEmpty && preB.isNotEmpty) return 1;
    if (preA.isNotEmpty && preB.isEmpty) return -1;
    if (preA != preB) return preA.compareTo(preB) > 0 ? 1 : -1;
    return 0;
  }

  static bool isNewerVersion(String remote, String current) =>
      compareVersions(remote, current) > 0;

  static String mapAndroidAbiToPlatformKey(String? abi) {
    final normalized = (abi ?? '').trim().toLowerCase();
    if (normalized == 'armeabi-v7a' || normalized == 'armeabi') {
      return 'android_arm32';
    }
    if (normalized == 'x86_64' || normalized == 'amd64') {
      return 'android_x86_64';
    }
    return 'android_arm64';
  }

  static Future<String> detectCurrentPlatformKey() async {
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isIOS) return 'ios';
    if (Platform.isAndroid) {
      try {
        final abi = await _nativeChannel.invokeMethod<String>('getDeviceAbi');
        return mapAndroidAbiToPlatformKey(abi);
      } catch (_) {
        return 'android_arm64';
      }
    }
    return 'unknown';
  }

  /// 创建支持优先走本机代理端口 (127.0.0.1:mixedPort) 的 HttpClient（解决 Dart 默认不读取 macOS 系统代理的问题）
  static HttpClient _createDartHttpClient({
    int? localProxyPort,
    Duration timeout = const Duration(seconds: 45),
  }) {
    final io = HttpClient()..connectionTimeout = timeout;
    if (localProxyPort != null && localProxyPort > 0) {
      io.findProxy = (_) => 'PROXY 127.0.0.1:$localProxyPort; DIRECT';
    }
    return io;
  }

  static Future<UpdateCheckResult> checkForUpdate({
    String? manifestUrl,
    http.Client? client,
    int? localProxyPort,
  }) async {
    final ownClient = client == null;
    final httpClient = client ??
        IOClient(_createDartHttpClient(
          localProxyPort: localProxyPort,
          timeout: const Duration(seconds: 15),
        ));
    final targetManifestUrl = manifestUrl ?? AppVersionInfo.defaultManifestUrl;
    final platformKey = await detectCurrentPlatformKey();
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': 'CatchMeProxy/${AppVersionInfo.currentVersion}',
    };

    try {
      UpdateManifest? manifest;
      String? lastError;

      try {
        final res = await httpClient
            .get(Uri.parse(targetManifestUrl), headers: headers)
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(res.bodyBytes));
          if (decoded is Map<String, dynamic>) {
            manifest = UpdateManifest.fromManifestJson(decoded);
          }
        } else {
          lastError = 'HTTP ${res.statusCode}';
        }
      } catch (e) {
        lastError = e.toString();
      }

      if (manifest == null && manifestUrl == null) {
        try {
          final apiRes = await httpClient
              .get(Uri.parse(AppVersionInfo.defaultReleasesApiUrl), headers: headers)
              .timeout(const Duration(seconds: 12));
          if (apiRes.statusCode == 200) {
            final decoded = jsonDecode(utf8.decode(apiRes.bodyBytes));
            if (decoded is Map<String, dynamic>) {
              manifest = UpdateManifest.fromGithubReleaseJson(decoded);
            }
          } else {
            lastError = 'GitHub Releases API HTTP ${apiRes.statusCode}';
          }
        } catch (e) {
          lastError = e.toString();
        }
      }

      if (manifest == null || manifest.version.isEmpty) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: AppVersionInfo.currentVersion,
          platformKey: platformKey,
          error: lastError ?? '暂未获取到有效版本清单，请确认更新源仓库已发布版本',
        );
      }

      final hasUpdate = isNewerVersion(manifest.version, AppVersionInfo.currentVersion);
      return UpdateCheckResult(
        hasUpdate: hasUpdate,
        currentVersion: AppVersionInfo.currentVersion,
        manifest: manifest,
        platformAsset: manifest.assetForPlatform(platformKey),
        platformKey: platformKey,
      );
    } finally {
      if (ownClient) {
        httpClient.close();
      }
    }
  }

  static Future<Directory> _resolveDownloadDirectory() async {
    if (Platform.isAndroid) {
      final supportDir = await AppFileHelper.getAppSupportDir();
      final dir = Directory(p.join(supportDir.path, 'updates'));
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    final dir = Directory(p.join(Directory.systemTemp.path, 'catchme_proxy_update'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 多线程分片探测：解析重定向后的最终直链、总字节数以及服务端是否支持 Range 断点续传
  static Future<({Uri resolvedUri, int totalBytes, bool supportsRange})> _probeDownloadTarget(
    Uri uri, {
    required int fallbackSize,
    int? localProxyPort,
  }) async {
    final probeClient = _createDartHttpClient(
      localProxyPort: localProxyPort,
      timeout: const Duration(seconds: 30),
    );
    try {
      final req = await probeClient.getUrl(uri).timeout(const Duration(seconds: 30));
      req.headers.set(HttpHeaders.userAgentHeader, 'CatchMeProxy/${AppVersionInfo.currentVersion}');
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      req.followRedirects = true;
      req.maxRedirects = 8;

      final res = await req.close().timeout(const Duration(seconds: 30));
      await res.drain<void>().timeout(const Duration(seconds: 10));

      var resolved = uri;
      for (final r in res.redirects) {
        resolved = resolved.resolveUri(r.location);
      }

      int totalBytes = fallbackSize;
      final contentRange = res.headers.value(HttpHeaders.contentRangeHeader) ?? '';
      final slashIdx = contentRange.lastIndexOf('/');
      if (slashIdx != -1) {
        final parsedTotal = int.tryParse(contentRange.substring(slashIdx + 1).trim());
        if (parsedTotal != null && parsedTotal > 0) {
          totalBytes = parsedTotal;
        }
      } else if (res.contentLength > 0 && res.statusCode == 200) {
        totalBytes = res.contentLength;
      }

      final acceptRanges = (res.headers.value(HttpHeaders.acceptRangesHeader) ?? '').toLowerCase();
      final supportsRange = res.statusCode == 206 || acceptRanges.contains('bytes');
      return (resolvedUri: resolved, totalBytes: totalBytes, supportsRange: supportsRange);
    } catch (_) {
      return (resolvedUri: uri, totalBytes: fallbackSize, supportsRange: false);
    } finally {
      probeClient.close(force: true);
    }
  }

  static Future<String> _computeFileSha256(File file) async {
    final digestOutput = _DigestAccumulator();
    final hashSink = sha256.startChunkedConversion(digestOutput);
    await for (final chunk in file.openRead()) {
      hashSink.add(chunk);
    }
    hashSink.close();
    return digestOutput.value?.toString().toLowerCase() ?? '';
  }

  static int? _parseTotalFromContentRange(String? contentRange) {
    if (contentRange == null || contentRange.isEmpty) return null;
    final slashIdx = contentRange.lastIndexOf('/');
    if (slashIdx == -1) return null;
    final total = int.tryParse(contentRange.substring(slashIdx + 1).trim());
    return (total != null && total > 0) ? total : null;
  }

  /// 支持 6 线程并行 Range 分片断点续传、单分片自动重试与 SHA-256 校验（不支持 Range 时无缝回退单流续传）
  static Future<File> downloadUpdatePackage({
    required PlatformAsset asset,
    void Function(int received, int total)? onProgress,
    UpdateCancelToken? cancelToken,
    http.Client? client,
    int? localProxyPort,
    int concurrency = 6,
    int minParallelBytes = 2 * 1024 * 1024,
  }) async {
    final downloadDir = await _resolveDownloadDirectory();
    final finalFile = File(p.join(downloadDir.path, asset.fileName));
    final partFile = File('${finalFile.path}.part');
    final metaFile = File('${finalFile.path}.meta.json');

    // 若目标包已完整下载且校验通过，直接秒复用
    if ((asset.size > 0 || asset.sha256.isNotEmpty) && await finalFile.exists()) {
      final finalLen = await finalFile.length();
      final sizeOk = asset.size <= 0 || finalLen == asset.size;
      if (sizeOk) {
        if (asset.sha256.isEmpty || (await _computeFileSha256(finalFile)) == asset.sha256.toLowerCase()) {
          onProgress?.call(finalLen, finalLen);
          return finalFile;
        }
      }
      await finalFile.delete();
    }

    final initialUri = Uri.parse(asset.url);
    final probe = (client == null && concurrency > 1)
        ? await _probeDownloadTarget(
            initialUri,
            fallbackSize: asset.size,
            localProxyPort: localProxyPort,
          )
        : (resolvedUri: initialUri, totalBytes: asset.size, supportsRange: false);

    if (cancelToken?.cancelled == true) {
      throw StateError('已暂停下载');
    }

    if (client == null &&
        probe.supportsRange &&
        probe.totalBytes >= minParallelBytes &&
        concurrency > 1) {
      return _downloadParallelChunks(
        resolvedUri: probe.resolvedUri,
        totalBytes: probe.totalBytes,
        expectedSha256: asset.sha256,
        partFile: partFile,
        metaFile: metaFile,
        finalFile: finalFile,
        concurrency: concurrency,
        localProxyPort: localProxyPort,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }

    return _downloadSingleStream(
      asset: asset,
      targetUri: probe.resolvedUri,
      partFile: partFile,
      finalFile: finalFile,
      localProxyPort: localProxyPort,
      onProgress: onProgress,
      cancelToken: cancelToken,
      client: client,
    );
  }

  static Future<File> _downloadParallelChunks({
    required Uri resolvedUri,
    required int totalBytes,
    required String expectedSha256,
    required File partFile,
    required File metaFile,
    required File finalFile,
    required int concurrency,
    int? localProxyPort,
    void Function(int received, int total)? onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    final workerCount = totalBytes < concurrency ? 1 : concurrency;
    final chunkSize = (totalBytes + workerCount - 1) ~/ workerCount;
    final chunkFiles = <File>[];
    final ranges = <({int index, int start, int end})>[];

    for (var i = 0; i < workerCount; i++) {
      final start = i * chunkSize;
      if (start >= totalBytes) break;
      final end = ((i + 1) * chunkSize - 1).clamp(start, totalBytes - 1);
      chunkFiles.add(File('${finalFile.path}.part.$i'));
      ranges.add((index: i, start: start, end: end));
    }

    // 校验断点续传元数据：版本/总大小/分片数变化时清理旧分片，否则保留断点继续下载
    bool canResumeChunks = false;
    if (await metaFile.exists()) {
      try {
        final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        canResumeChunks = meta['totalBytes'] == totalBytes &&
            (meta['sha256'] ?? '') == expectedSha256 &&
            meta['workerCount'] == ranges.length;
      } catch (_) {
        canResumeChunks = false;
      }
    }
    if (!canResumeChunks) {
      for (final cf in chunkFiles) {
        if (await cf.exists()) await cf.delete();
      }
      await metaFile.writeAsString(
        jsonEncode({
          'totalBytes': totalBytes,
          'sha256': expectedSha256,
          'workerCount': ranges.length,
        }),
        flush: true,
      );
    }

    final chunkReceived = List<int>.filled(ranges.length, 0);
    for (final range in ranges) {
      final cf = chunkFiles[range.index];
      final expectedLen = range.end - range.start + 1;
      if (await cf.exists()) {
        final len = await cf.length();
        if (len > 0 && len <= expectedLen) {
          chunkReceived[range.index] = len;
        } else {
          await cf.delete();
        }
      }
    }

    var lastEmitMs = 0;

    void emitProgress({bool force = false}) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final sum = chunkReceived.fold<int>(0, (a, b) => a + b);
      if (force || nowMs - lastEmitMs >= 80 || sum >= totalBytes) {
        lastEmitMs = nowMs;
        onProgress?.call(sum, totalBytes);
      }
    }

    if (chunkReceived.any((v) => v > 0)) {
      emitProgress(force: true);
    }

    Future<void> runChunkWorker(({int index, int start, int end}) range) async {
      final chunkFile = chunkFiles[range.index];
      final expectedLen = range.end - range.start + 1;

      for (var attempt = 0; attempt < 3; attempt++) {
        if (cancelToken?.cancelled == true) {
          throw StateError('已暂停下载');
        }

        var existingLen = await chunkFile.exists() ? await chunkFile.length() : 0;
        if (existingLen > expectedLen) {
          await chunkFile.delete();
          existingLen = 0;
        }
        chunkReceived[range.index] = existingLen;
        if (existingLen == expectedLen) {
          emitProgress();
          return;
        }

        final chunkClient = IOClient(_createDartHttpClient(
          localProxyPort: localProxyPort,
          timeout: const Duration(seconds: 45),
        ));
        IOSink? chunkSink;
        try {
          final reqStart = range.start + existingLen;
          final req = http.Request('GET', resolvedUri)
            ..headers['User-Agent'] = 'CatchMeProxy/${AppVersionInfo.currentVersion}'
            ..headers['Range'] = 'bytes=$reqStart-${range.end}';
          final streamed = await chunkClient.send(req).timeout(const Duration(seconds: 45));
          if (streamed.statusCode != 206 && streamed.statusCode != 200) {
            throw HttpException('分片下载失败: HTTP ${streamed.statusCode}');
          }

          final bool appendMode = streamed.statusCode == 206 && existingLen > 0;
          if (!appendMode) {
            chunkReceived[range.index] = 0;
          }
          chunkSink = chunkFile.openWrite(mode: appendMode ? FileMode.append : FileMode.write);
          await for (final data in streamed.stream) {
            if (cancelToken?.cancelled == true) {
              throw StateError('已暂停下载');
            }
            chunkSink.add(data);
            chunkReceived[range.index] += data.length;
            emitProgress();
          }

          await chunkSink.flush();
          await chunkSink.close();
          chunkSink = null;

          if (chunkReceived[range.index] != expectedLen) {
            throw StateError(
              '分片 #${range.index} 长度校验异常 (${chunkReceived[range.index]} / $expectedLen)',
            );
          }
          return;
        } catch (e) {
          try {
            await chunkSink?.flush();
            await chunkSink?.close();
          } catch (_) {}
          if (cancelToken?.cancelled == true || attempt == 2) {
            rethrow;
          }
          await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
        } finally {
          chunkClient.close();
        }
      }
    }

    IOSink? mergeSink;
    try {
      await Future.wait(ranges.map(runChunkWorker));
      emitProgress(force: true);

      if (await partFile.exists()) {
        await partFile.delete();
      }
      mergeSink = partFile.openWrite();
      final digestOutput = _DigestAccumulator();
      final hashSink = sha256.startChunkedConversion(digestOutput);

      for (final chunkFile in chunkFiles) {
        if (cancelToken?.cancelled == true) {
          throw StateError('已暂停下载');
        }
        await for (final data in chunkFile.openRead()) {
          mergeSink.add(data);
          hashSink.add(data);
        }
      }

      hashSink.close();
      await mergeSink.flush();
      await mergeSink.close();
      mergeSink = null;

      final actualSha256 = digestOutput.value?.toString().toLowerCase() ?? '';
      if (expectedSha256.isNotEmpty && actualSha256 != expectedSha256.toLowerCase()) {
        // 校验失败属于文件损坏，清理所有分片与元数据重新下载
        for (final cf in chunkFiles) {
          if (await cf.exists()) await cf.delete();
        }
        if (await metaFile.exists()) await metaFile.delete();
        if (await partFile.exists()) await partFile.delete();
        throw StateError('安装包 SHA-256 校验未通过，文件可能损坏或被篡改');
      }

      for (final cf in chunkFiles) {
        if (await cf.exists()) await cf.delete();
      }
      if (await metaFile.exists()) await metaFile.delete();
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      return await partFile.rename(finalFile.path);
    } catch (_) {
      try {
        await mergeSink?.close();
      } catch (_) {}
      // 注意：网络错误或用户暂停时保留 chunkFiles 和 metaFile，支持下次断点续传；仅清理未完成的合并文件
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<File> _downloadSingleStream({
    required PlatformAsset asset,
    required Uri targetUri,
    required File partFile,
    required File finalFile,
    int? localProxyPort,
    void Function(int received, int total)? onProgress,
    UpdateCancelToken? cancelToken,
    http.Client? client,
  }) async {
    final ownClient = client == null;
    final httpClient = client ??
        IOClient(_createDartHttpClient(
          localProxyPort: localProxyPort,
          timeout: const Duration(seconds: 45),
        ));
    IOSink? fileSink;
    try {
      var existingLen = await partFile.exists() ? await partFile.length() : 0;
      if (asset.size > 0 && existingLen > asset.size) {
        await partFile.delete();
        existingLen = 0;
      }

      if (asset.size > 0 && existingLen == asset.size) {
        if (asset.sha256.isEmpty || (await _computeFileSha256(partFile)) == asset.sha256.toLowerCase()) {
          onProgress?.call(existingLen, existingLen);
          if (await finalFile.exists()) await finalFile.delete();
          return await partFile.rename(finalFile.path);
        } else {
          await partFile.delete();
          existingLen = 0;
        }
      }

      final req = http.Request('GET', targetUri)
        ..headers['User-Agent'] = 'CatchMeProxy/${AppVersionInfo.currentVersion}';
      if (existingLen > 0) {
        req.headers['Range'] = 'bytes=$existingLen-';
      }

      final streamed = await httpClient.send(req).timeout(const Duration(seconds: 45));
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw HttpException('下载安装包失败: HTTP ${streamed.statusCode}');
      }

      final bool isResumed206 = streamed.statusCode == 206 && existingLen > 0;
      var receivedBytes = isResumed206 ? existingLen : 0;
      final totalBytes = isResumed206
          ? (_parseTotalFromContentRange(streamed.headers['content-range']) ??
              (asset.size > 0
                  ? asset.size
                  : (streamed.contentLength != null ? existingLen + streamed.contentLength! : -1)))
          : (streamed.contentLength ?? asset.size);

      if (isResumed206) {
        onProgress?.call(receivedBytes, totalBytes);
      }

      fileSink = partFile.openWrite(mode: isResumed206 ? FileMode.append : FileMode.write);
      var lastEmitMs = 0;

      await for (final chunk in streamed.stream) {
        if (cancelToken?.cancelled == true) {
          throw StateError('已暂停下载');
        }
        fileSink.add(chunk);
        receivedBytes += chunk.length;

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastEmitMs >= 80 || (totalBytes > 0 && receivedBytes >= totalBytes)) {
          lastEmitMs = nowMs;
          onProgress?.call(receivedBytes, totalBytes);
        }
      }

      await fileSink.flush();
      await fileSink.close();
      fileSink = null;

      onProgress?.call(receivedBytes, totalBytes > 0 ? totalBytes : receivedBytes);

      if (asset.sha256.isNotEmpty) {
        final actualSha256 = await _computeFileSha256(partFile);
        if (actualSha256 != asset.sha256.toLowerCase()) {
          if (await partFile.exists()) await partFile.delete();
          throw StateError('安装包 SHA-256 校验未通过，文件可能损坏或被篡改');
        }
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      return await partFile.rename(finalFile.path);
    } catch (_) {
      // 网络中断或暂停时刷新并保留已写盘的 .part 文件，供下次断点续传
      try {
        await fileSink?.flush();
        await fileSink?.close();
      } catch (_) {}
      rethrow;
    } finally {
      if (ownClient) {
        httpClient.close();
      }
    }
  }

  static Future<UpdateInstallOutcome> installUpdate({
    required File packageFile,
    required Future<void> Function() onBeforeAppExit,
  }) async {
    if (Platform.isWindows) {
      return _installWindowsZip(packageFile: packageFile, onBeforeAppExit: onBeforeAppExit);
    }
    if (Platform.isMacOS) {
      return _installMacOsZip(packageFile: packageFile, onBeforeAppExit: onBeforeAppExit);
    }
    if (Platform.isAndroid) {
      try {
        final status = await _nativeChannel.invokeMethod<String>('installApk', {
          'filePath': packageFile.path,
        });
        if (status == 'NEED_PERMISSION') {
          return const UpdateInstallOutcome(
            launched: false,
            needsAndroidInstallPermission: true,
            message: '请在系统设置中允许「你追我呀」安装未知来源应用，授权后返回再次点击「安装更新」即可。',
          );
        }
        if (status == 'STARTED') {
          return const UpdateInstallOutcome(
            launched: true,
            message: '已拉起系统安装器，请按提示完成覆盖安装。',
          );
        }
        return UpdateInstallOutcome(
          launched: false,
          message: '无法拉起安装程序 ($status)',
        );
      } catch (e) {
        return UpdateInstallOutcome(
          launched: false,
          message: '拉起 APK 安装失败: $e',
        );
      }
    }
    return const UpdateInstallOutcome(
      launched: false,
      message: '当前平台不支持应用内自动安装，请前往发布页手动下载安装包。',
    );
  }

  /// 通过 WScript.Shell (无黑框) 或 cmd start 启动独立的 PowerShell 更新脚本。
  /// 注：Windows 上直接用 ProcessStartMode.detached 启动 powershell.exe 会因缺少控制台句柄而静默秒退。
  static Future<File?> launchDetachedWindowsPowerShellScript(
    File scriptFile, {
    Directory? workDir,
  }) async {
    final systemRoot = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    final psCandidate =
        File('$systemRoot\\System32\\WindowsPowerShell\\v1.0\\powershell.exe');
    final psExe =
        await psCandidate.exists() ? psCandidate.path : 'powershell.exe';
    final wscriptCandidate = File('$systemRoot\\System32\\wscript.exe');

    String vbsEscape(String val) => val.replaceAll('"', '""');

    if (await wscriptCandidate.exists()) {
      final targetDir = workDir ?? scriptFile.parent;
      final baseName = p.basenameWithoutExtension(scriptFile.path);
      final vbsFile = File(p.join(targetDir.path, '${baseName}_launcher.vbs'));
      final psCmd =
          '"${vbsEscape(psExe)}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "${vbsEscape(scriptFile.path)}"';
      final vbsContent =
          'Dim sh\r\nSet sh = CreateObject("WScript.Shell")\r\nsh.Run "${vbsEscape(psCmd)}", 0, False\r\n';
      final utf16LeBom = <int>[0xFF, 0xFE];
      for (final unit in vbsContent.codeUnits) {
        utf16LeBom.add(unit & 0xFF);
        utf16LeBom.add((unit >> 8) & 0xFF);
      }
      await vbsFile.writeAsBytes(utf16LeBom, flush: true);

      try {
        await Process.start(
          wscriptCandidate.path,
          ['//B', '//Nologo', vbsFile.path],
          mode: ProcessStartMode.detached,
        );
        return vbsFile;
      } catch (_) {}
    }

    final cmdCandidate = File('$systemRoot\\System32\\cmd.exe');
    final cmdExe = await cmdCandidate.exists() ? cmdCandidate.path : 'cmd.exe';
    await Process.start(
      cmdExe,
      [
        '/c',
        'start',
        '""',
        '/min',
        psExe,
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        scriptFile.path,
      ],
      mode: ProcessStartMode.detached,
    );
    return null;
  }

  static Future<UpdateInstallOutcome> _installWindowsZip({
    required File packageFile,
    required Future<void> Function() onBeforeAppExit,
  }) async {
    final exePath = Platform.resolvedExecutable;
    final appDir = File(exePath).parent.path;
    final exeName = p.basename(exePath);
    final updateDir = Directory(p.join(Directory.systemTemp.path, 'catchme_proxy_update'));
    if (!await updateDir.exists()) await updateDir.create(recursive: true);

    final scriptFile = File(p.join(updateDir.path, 'catchme_updater.ps1'));
    final vbsLauncherPath = p.join(updateDir.path, 'catchme_updater_launcher.vbs');
    final logFile = File(p.join(updateDir.path, 'updater.log'));
    final stageDir = p.join(updateDir.path, 'stage_${DateTime.now().millisecondsSinceEpoch}');

    String psEscape(String val) => val.replaceAll("'", "''");

    final scriptContent = '''
\$ErrorActionPreference = 'Stop'
\$targetPid = $pid
\$zipPath = '${psEscape(packageFile.path)}'
\$stageDir = '${psEscape(stageDir)}'
\$appDir = '${psEscape(appDir)}'
\$exeName = '${psEscape(exeName)}'
\$logPath = '${psEscape(logFile.path)}'
\$vbsPath = '${psEscape(vbsLauncherPath)}'
\$copyOk = \$false

function Write-UpdateLog([string]\$msg) {
  try {
    \$ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    [System.IO.File]::AppendAllText(\$logPath, "[\$ts] \$msg`r`n", [System.Text.Encoding]::UTF8)
  } catch {}
}

function Stop-CatchMeCore {
  try {
    Get-Process -Name 'sing-box' -ErrorAction SilentlyContinue | ForEach-Object {
      try {
        if (\$_.Path -and \$_.Path.StartsWith(\$appDir, [System.StringComparison]::OrdinalIgnoreCase)) {
          Stop-Process -Id \$_.Id -Force -ErrorAction SilentlyContinue
        }
      } catch {}
    }
  } catch {}
}

Write-UpdateLog "Start Windows update: pid=\$targetPid zip=\$zipPath appDir=\$appDir"

for (\$i = 0; \$i -lt 30; \$i++) {
  if (-not (Get-Process -Id \$targetPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 500
}
if (Get-Process -Id \$targetPid -ErrorAction SilentlyContinue) {
  Write-UpdateLog "App process still alive after 15s, forcing termination"
  Stop-Process -Id \$targetPid -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 800
}

Stop-CatchMeCore
Start-Sleep -Milliseconds 600

try {
  if (Test-Path -LiteralPath \$stageDir) {
    Remove-Item -LiteralPath \$stageDir -Recurse -Force -ErrorAction SilentlyContinue
  }
  Expand-Archive -LiteralPath \$zipPath -DestinationPath \$stageDir -Force

  \$copySource = \$stageDir
  \$innerExe = Get-ChildItem -LiteralPath \$stageDir -Filter \$exeName -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
  if (\$innerExe) {
    \$copySource = \$innerExe.DirectoryName
  }

  \$lastErr = \$null
  for (\$attempt = 1; \$attempt -le 5; \$attempt++) {
    try {
      Copy-Item -Path (Join-Path \$copySource '*') -Destination \$appDir -Recurse -Force
      \$copyOk = \$true
      Write-UpdateLog "Package files replaced on attempt \$attempt"
      break
    } catch {
      \$lastErr = \$_
      Write-UpdateLog "Copy attempt \$attempt failed: \$_"
      Stop-CatchMeCore
      Start-Sleep -Milliseconds 1000
    }
  }
  if (-not \$copyOk) {
    throw \$lastErr
  }
} catch {
  Write-UpdateLog "ERROR: Update failed - \$_"
} finally {
  if (\$copyOk) {
    Remove-Item -LiteralPath \$zipPath -Force -ErrorAction SilentlyContinue
  }
  Remove-Item -LiteralPath \$stageDir -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath \$vbsPath -Force -ErrorAction SilentlyContinue

  \$targetExe = Join-Path \$appDir \$exeName
  if (Test-Path -LiteralPath \$targetExe) {
    Write-UpdateLog "Relaunching \$targetExe (copyOk=\$copyOk)"
    try {
      Start-Process -FilePath \$targetExe -WorkingDirectory \$appDir
    } catch {
      Write-UpdateLog "ERROR: Relaunch failed - \$_"
    }
  } else {
    Write-UpdateLog "ERROR: Target executable missing: \$targetExe"
  }
}
''';

    // 写入带 UTF-8 BOM 的脚本，保证 Windows PowerShell 5.1 正确识别中文路径
    final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(scriptContent)];
    await scriptFile.writeAsBytes(bytes, flush: true);

    await onBeforeAppExit();

    await launchDetachedWindowsPowerShellScript(scriptFile, workDir: updateDir);

    try {
      await _windowChannel.invokeMethod('exitApp');
      Future<void>.delayed(const Duration(milliseconds: 250), () => exit(0));
    } catch (_) {
      exit(0);
    }

    return const UpdateInstallOutcome(
      launched: true,
      message: '正在安装更新并重启应用...',
    );
  }

  static Future<UpdateInstallOutcome> _installMacOsZip({
    required File packageFile,
    required Future<void> Function() onBeforeAppExit,
  }) async {
    var current = File(Platform.resolvedExecutable).parent;
    String? appBundlePath;
    for (var i = 0; i < 6; i++) {
      if (current.path.toLowerCase().endsWith('.app')) {
        appBundlePath = current.path;
        break;
      }
      current = current.parent;
    }

    final stageDir = '/tmp/catchme_update_stage_${DateTime.now().millisecondsSinceEpoch}';
    final scriptFile = File('/tmp/catchme_updater.sh');
    String shEscape(String v) => "'${v.replaceAll("'", "'\\''")}'";

    final targetApp = appBundlePath ?? '/Applications/catchme_proxy.app';
    final parentDir = Directory(targetApp).parent.path;

    final scriptContent = '''#!/bin/sh
TARGET_PID=$pid
ZIP_PATH=${shEscape(packageFile.path)}
STAGE_DIR=${shEscape(stageDir)}
TARGET_APP=${shEscape(targetApp)}
PARENT_DIR=${shEscape(parentDir)}
LOG_FILE="/tmp/catchme_updater.log"

log_msg() {
  echo "[\$(date '+%Y-%m-%d %H:%M:%S')] \$1" >> "\$LOG_FILE"
}

> "\$LOG_FILE"
log_msg "Start macOS update: pid=\$TARGET_PID target=\$TARGET_APP zip=\$ZIP_PATH"

i=0
while [ \$i -lt 30 ]; do
  if ! kill -0 "\$TARGET_PID" 2>/dev/null; then
    break
  fi
  sleep 0.5
  i=\$((i + 1))
done
if kill -0 "\$TARGET_PID" 2>/dev/null; then
  log_msg "App still running after 15s, forcing SIGKILL"
  kill -9 "\$TARGET_PID" 2>/dev/null || true
  sleep 0.5
fi

rm -rf "\$STAGE_DIR" 2>/dev/null || true
mkdir -p "\$STAGE_DIR"
if ! ditto -xk "\$ZIP_PATH" "\$STAGE_DIR" >> "\$LOG_FILE" 2>&1; then
  log_msg "ERROR: ditto extract failed"
  [ -e "\$TARGET_APP" ] && open "\$TARGET_APP" >> "\$LOG_FILE" 2>&1 || true
  exit 1
fi

NEW_APP=\$(find "\$STAGE_DIR" -maxdepth 2 -name "*.app" -type d | head -n 1)
if [ -n "\$NEW_APP" ] && [ -w "\$PARENT_DIR" ]; then
  BACKUP_APP="\${TARGET_APP}.bak.\$\$"
  rm -rf "\$BACKUP_APP" 2>/dev/null || true
  if [ -e "\$TARGET_APP" ]; then
    if ! mv "\$TARGET_APP" "\$BACKUP_APP" >> "\$LOG_FILE" 2>&1; then
      log_msg "WARN: Could not move old bundle to backup, falling back to Finder"
      open "\$STAGE_DIR" >> "\$LOG_FILE" 2>&1 || true
      open "\$TARGET_APP" >> "\$LOG_FILE" 2>&1 || true
      exit 1
    fi
  fi

  if ditto "\$NEW_APP" "\$TARGET_APP" >> "\$LOG_FILE" 2>&1; then
    log_msg "Replaced app bundle successfully"
    xattr -dr com.apple.quarantine "\$TARGET_APP" 2>/dev/null || true
    rm -rf "\$BACKUP_APP" "\$STAGE_DIR" "\$ZIP_PATH" 2>/dev/null || true
    open "\$TARGET_APP" >> "\$LOG_FILE" 2>&1 || true
  else
    log_msg "ERROR: ditto install failed, restoring backup"
    rm -rf "\$TARGET_APP" 2>/dev/null || true
    [ -e "\$BACKUP_APP" ] && mv "\$BACKUP_APP" "\$TARGET_APP" >> "\$LOG_FILE" 2>&1 || true
    open "\$STAGE_DIR" >> "\$LOG_FILE" 2>&1 || true
    [ -e "\$TARGET_APP" ] && open "\$TARGET_APP" >> "\$LOG_FILE" 2>&1 || true
  fi
else
  log_msg "Fallback: NEW_APP='\$NEW_APP' writable_parent=\$([ -w "\$PARENT_DIR" ] && echo yes || echo no)"
  open "\$STAGE_DIR" >> "\$LOG_FILE" 2>&1 || true
  [ -e "\$TARGET_APP" ] && open "\$TARGET_APP" >> "\$LOG_FILE" 2>&1 || true
fi
''';

    await scriptFile.writeAsString(scriptContent, flush: true);
    await Process.run('chmod', ['+x', scriptFile.path]);

    await onBeforeAppExit();

    await Process.start(
      '/bin/sh',
      [scriptFile.path],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  static Future<bool> openExternalUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', trimmed], runInShell: true);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [trimmed]);
        return true;
      }
      if (Platform.isAndroid || Platform.isIOS) {
        final ok = await _nativeChannel.invokeMethod<bool>('openUrl', {'url': trimmed});
        return ok ?? true;
      }
    } catch (_) {}
    return false;
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '未知大小';
    const mb = 1024 * 1024;
    if (bytes >= mb) {
      return '${(bytes / mb).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}
