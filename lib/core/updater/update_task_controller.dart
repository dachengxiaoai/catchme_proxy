import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app_updater.dart';

class UpdateTaskState {
  final UpdateCheckResult? activeCheckResult;
  final bool downloading;
  final bool installing;
  final int receivedBytes;
  final int totalBytes;
  final double speedBytesPerSec;
  final String? statusText;
  final String? errorText;
  final File? downloadedFile;

  const UpdateTaskState({
    this.activeCheckResult,
    this.downloading = false,
    this.installing = false,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec = 0,
    this.statusText,
    this.errorText,
    this.downloadedFile,
  });

  double? get progress =>
      (totalBytes > 0 && (downloading || receivedBytes > 0))
          ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
          : null;

  UpdateTaskState copyWith({
    UpdateCheckResult? activeCheckResult,
    bool clearActiveCheckResult = false,
    bool? downloading,
    bool? installing,
    int? receivedBytes,
    int? totalBytes,
    double? speedBytesPerSec,
    String? statusText,
    bool clearStatusText = false,
    String? errorText,
    bool clearErrorText = false,
    File? downloadedFile,
    bool clearDownloadedFile = false,
  }) {
    return UpdateTaskState(
      activeCheckResult: clearActiveCheckResult
          ? null
          : (activeCheckResult ?? this.activeCheckResult),
      downloading: downloading ?? this.downloading,
      installing: installing ?? this.installing,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      statusText: clearStatusText ? null : (statusText ?? this.statusText),
      errorText: clearErrorText ? null : (errorText ?? this.errorText),
      downloadedFile: clearDownloadedFile
          ? null
          : (downloadedFile ?? this.downloadedFile),
    );
  }
}

final updateTaskProvider =
    NotifierProvider<UpdateTaskController, UpdateTaskState>(UpdateTaskController.new);

/// 持久化后台更新任务控制器：关闭或最小化更新窗口时不会中断下载，支持断点续传与下载完成后自动升级
class UpdateTaskController extends Notifier<UpdateTaskState> {
  UpdateCancelToken? _cancelToken;

  @override
  UpdateTaskState build() {
    ref.onDispose(() {
      _cancelToken?.cancel();
    });
    return const UpdateTaskState();
  }

  Future<void> startDownloadAndInstall({
    required UpdateCheckResult checkResult,
    required int? localProxyPort,
    required Future<void> Function() onBeforeAppExit,
    void Function(String message)? onToast,
  }) async {
    if (state.downloading || state.installing) return;
    final manifest = checkResult.manifest;
    final asset = checkResult.platformAsset;
    if (manifest == null) return;

    if (Platform.isIOS || asset == null) {
      final targetUrl =
          asset?.url.isNotEmpty == true ? asset!.url : manifest.releasePageUrl;
      await AppUpdater.openExternalUrl(targetUrl);
      return;
    }

    final existingFile = state.downloadedFile;
    if (existingFile != null &&
        state.activeCheckResult?.manifest?.version == manifest.version &&
        await existingFile.exists()) {
      await installDownloaded(
        onBeforeAppExit: onBeforeAppExit,
        onToast: onToast,
      );
      return;
    }

    final token = UpdateCancelToken();
    _cancelToken = token;
    final sessionStartMs = DateTime.now().millisecondsSinceEpoch;
    int? initialSessionBytes;

    state = state.copyWith(
      activeCheckResult: checkResult,
      downloading: true,
      installing: false,
      totalBytes: asset.size,
      speedBytesPerSec: 0,
      clearErrorText: true,
      clearDownloadedFile: true,
      statusText: state.receivedBytes > 0
          ? '正在恢复断点续传连接...'
          : '正在建立多线程连接...',
    );

    try {
      final file = await AppUpdater.downloadUpdatePackage(
        asset: asset,
        cancelToken: token,
        localProxyPort: localProxyPort,
        onProgress: (received, total) {
          initialSessionBytes ??= received;
          final elapsedSec =
              ((DateTime.now().millisecondsSinceEpoch - sessionStartMs) / 1000.0)
                  .clamp(0.1, 86400.0);
          final delta = (received - initialSessionBytes!).clamp(0, received);
          final bytesPerSec = delta > 0 ? delta / elapsedSec : 0.0;
          final speedText = bytesPerSec >= 1024 * 1024
              ? '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s'
              : '${(bytesPerSec / 1024).toStringAsFixed(0)} KB/s';
          final resolvedTotal = total > 0 ? total : asset.size;
          state = state.copyWith(
            receivedBytes: received,
            totalBytes: resolvedTotal,
            speedBytesPerSec: bytesPerSec,
            statusText:
                '多线程下载中... ${AppUpdater.formatBytes(received)}'
                '${resolvedTotal > 0 ? ' / ${AppUpdater.formatBytes(resolvedTotal)}' : ''}'
                '${delta > 0 ? ' · $speedText' : ''}',
          );
        },
      );

      state = state.copyWith(
        downloading: false,
        downloadedFile: file,
        statusText: '下载并校验完成，正在准备安装...',
      );

      await installDownloaded(
        onBeforeAppExit: onBeforeAppExit,
        onToast: onToast,
      );
    } catch (e) {
      final isCancelled = _cancelToken?.cancelled == true;
      state = state.copyWith(
        downloading: false,
        installing: false,
        speedBytesPerSec: 0,
        statusText: isCancelled ? '已暂停下载（已保留进度，可断点续传）' : null,
        errorText: isCancelled ? null : '更新失败（已保留进度可断点续传）: $e',
      );
    } finally {
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
    }
  }

  void cancelDownload() {
    if (!state.downloading) return;
    _cancelToken?.cancel();
    state = state.copyWith(
      downloading: false,
      speedBytesPerSec: 0,
      statusText: '已暂停下载（已保留进度，可断点续传）',
      clearErrorText: true,
    );
  }

  Future<void> installDownloaded({
    required Future<void> Function() onBeforeAppExit,
    void Function(String message)? onToast,
  }) async {
    final file = state.downloadedFile;
    if (file == null || !await file.exists()) {
      state = state.copyWith(
        clearDownloadedFile: true,
        errorText: '未找到已下载的安装包，请重新下载',
      );
      return;
    }

    state = state.copyWith(
      installing: true,
      clearErrorText: true,
      statusText: Platform.isAndroid
          ? '正在拉起 Android 系统安装器...'
          : '正在停止代理内核并覆盖升级...',
    );

    final outcome = await AppUpdater.installUpdate(
      packageFile: file,
      onBeforeAppExit: onBeforeAppExit,
    );

    if (outcome.needsAndroidInstallPermission) {
      state = state.copyWith(
        installing: false,
        statusText: outcome.message,
      );
    } else if (!outcome.launched) {
      state = state.copyWith(
        installing: false,
        errorText: outcome.message,
        clearStatusText: true,
      );
    } else {
      state = state.copyWith(
        installing: false,
        statusText: outcome.message,
      );
    }

    if (outcome.launched && Platform.isAndroid) {
      onToast?.call(outcome.message);
    }
  }

  void clearError() {
    state = state.copyWith(clearErrorText: true);
  }
}
