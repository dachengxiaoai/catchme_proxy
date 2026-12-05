import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/state/app_controller.dart';
import '../../core/updater/app_updater.dart';

class UpdateDialog extends ConsumerStatefulWidget {
  final SkinPalette palette;
  final UpdateCheckResult checkResult;
  final void Function(String message)? onShowToast;

  const UpdateDialog({
    super.key,
    required this.palette,
    required this.checkResult,
    this.onShowToast,
  });

  static Future<void> show(
    BuildContext context, {
    required SkinPalette palette,
    required UpdateCheckResult checkResult,
    void Function(String message)? onShowToast,
  }) {
    final isForce = checkResult.manifest?.forceUpdate == true;
    return showDialog<void>(
      context: context,
      barrierDismissible: !isForce,
      builder: (_) => UpdateDialog(
        palette: palette,
        checkResult: checkResult,
        onShowToast: onShowToast,
      ),
    );
  }

  @override
  ConsumerState<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<UpdateDialog> {
  bool _downloading = false;
  bool _installing = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _statusText;
  String? _errorText;
  File? _downloadedFile;
  UpdateCancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _startDownloadAndInstall() async {
    final manifest = widget.checkResult.manifest;
    final asset = widget.checkResult.platformAsset;
    if (manifest == null) return;

    if (Platform.isIOS || asset == null) {
      final targetUrl = asset?.url.isNotEmpty == true ? asset!.url : manifest.releasePageUrl;
      await AppUpdater.openExternalUrl(targetUrl);
      return;
    }

    if (_downloadedFile != null && await _downloadedFile!.exists()) {
      await _triggerInstall(_downloadedFile!);
      return;
    }

    final token = UpdateCancelToken();
    final downloadStartMs = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _cancelToken = token;
      _downloading = true;
      _receivedBytes = 0;
      _totalBytes = asset.size;
      _errorText = null;
      _statusText = '正在建立多线程连接...';
    });

    try {
      final appState = ref.read(appControllerProvider);
      final file = await AppUpdater.downloadUpdatePackage(
        asset: asset,
        cancelToken: token,
        localProxyPort: appState.connected ? appState.mixedPort : null,
        onProgress: (received, total) {
          if (!mounted) return;
          final elapsedSec = ((DateTime.now().millisecondsSinceEpoch - downloadStartMs) / 1000.0)
              .clamp(0.1, 86400.0);
          final bytesPerSec = received / elapsedSec;
          final speedText = bytesPerSec >= 1024 * 1024
              ? '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s'
              : '${(bytesPerSec / 1024).toStringAsFixed(0)} KB/s';
          setState(() {
            _receivedBytes = received;
            _totalBytes = total > 0 ? total : asset.size;
            _statusText = '多线程下载中... ${AppUpdater.formatBytes(received)}'
                '${_totalBytes > 0 ? ' / ${AppUpdater.formatBytes(_totalBytes)}' : ''}'
                ' · $speedText';
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedFile = file;
        _statusText = '下载并校验完成，正在准备安装...';
      });

      await _triggerInstall(file);
    } catch (e) {
      if (!mounted) return;
      final isCancelled = _cancelToken?.cancelled == true;
      setState(() {
        _downloading = false;
        _installing = false;
        _statusText = null;
        _errorText = isCancelled ? '已取消下载' : '更新失败: $e';
      });
    }
  }

  Future<void> _triggerInstall(File file) async {
    setState(() {
      _installing = true;
      _errorText = null;
      _statusText = Platform.isAndroid
          ? '正在拉起 Android 系统安装器...'
          : '正在停止代理内核并覆盖升级...';
    });

    final outcome = await AppUpdater.installUpdate(
      packageFile: file,
      onBeforeAppExit: () => ref.read(appControllerProvider.notifier).shutdownForExit(),
    );

    if (!mounted) return;
    setState(() {
      _installing = false;
      if (outcome.needsAndroidInstallPermission) {
        _statusText = outcome.message;
      } else if (!outcome.launched) {
        _errorText = outcome.message;
        _statusText = null;
      } else {
        _statusText = outcome.message;
      }
    });

    if (outcome.launched && Platform.isAndroid) {
      widget.onShowToast?.call(outcome.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final manifest = widget.checkResult.manifest;
    final asset = widget.checkResult.platformAsset;
    final isForce = manifest?.forceUpdate == true;
    final notes = (manifest?.notes.isNotEmpty == true)
        ? manifest!.notes
        : '• 性能优化与稳定性改进\n• 修复已知连接与订阅兼容性问题';

    final double? progressValue = (_totalBytes > 0 && _downloading)
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;

    final bool canInAppInstall = !Platform.isIOS && asset != null;

    return PopScope(
      canPop: !isForce && !_installing,
      child: Dialog(
        backgroundColor: palette.surfaceSolid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: palette.borderStrong),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: palette.brandGradient,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '发现新版本',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: palette.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: palette.accentPrimary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: palette.accentPrimary.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Text(
                                  'v${widget.checkResult.currentVersion} → v${manifest?.version ?? ''}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: palette.accentPrimary,
                                  ),
                                ),
                              ),
                              if (isForce) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: palette.danger.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '必需更新',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: palette.danger,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            asset != null
                                ? '安装包：${asset.fileName} (${AppUpdater.formatBytes(asset.size)})'
                                : '请前往发布页下载对应平台最新安装包',
                            style: TextStyle(fontSize: 11, color: palette.textMuted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  constraints: const BoxConstraints(maxHeight: 190),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: palette.bgPrimary,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.borderSubtle),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      notes,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.55,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                ),
                if (_downloading || _installing || _statusText != null) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: _installing ? null : progressValue,
                      minHeight: 7,
                      backgroundColor: palette.borderSubtle,
                      valueColor: AlwaysStoppedAnimation<Color>(palette.accentPrimary),
                    ),
                  ),
                  if (_statusText != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _statusText!,
                      style: TextStyle(fontSize: 11, color: palette.textMuted),
                    ),
                  ],
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: palette.danger.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.danger.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      _errorText!,
                      style: TextStyle(fontSize: 11, color: palette.danger),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: palette.brandGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ElevatedButton.icon(
                    onPressed: (_downloading || _installing) ? null : _startDownloadAndInstall,
                    icon: Icon(
                      canInAppInstall ? Icons.download_rounded : Icons.open_in_new_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    label: Text(
                      _downloadedFile != null
                          ? '安装更新'
                          : (canInAppInstall
                              ? (Platform.isAndroid ? '下载并覆盖安装' : '立即下载并自动更新')
                              : '前往下载新版本'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      disabledBackgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () {
                        final pageUrl = manifest?.releasePageUrl ?? AppVersionInfo.defaultReleasesPageUrl;
                        AppUpdater.openExternalUrl(pageUrl);
                      },
                      child: Text(
                        '打开发布页',
                        style: TextStyle(fontSize: 12, color: palette.accentPrimary),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isForce && !_downloading && !_installing)
                          TextButton(
                            onPressed: () {
                              if (manifest != null) {
                                ref.read(appControllerProvider.notifier).skipUpdateVersion(manifest.version);
                              }
                              Navigator.of(context).pop();
                            },
                            child: Text(
                              '忽略此版本',
                              style: TextStyle(fontSize: 12, color: palette.textMuted),
                            ),
                          ),
                        if (_downloading)
                          TextButton(
                            onPressed: () {
                              _cancelToken?.cancel();
                            },
                            child: Text(
                              '取消下载',
                              style: TextStyle(fontSize: 12, color: palette.danger),
                            ),
                          )
                        else if (!isForce && !_installing)
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(
                              '稍后再说',
                              style: TextStyle(fontSize: 12, color: palette.textMuted),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
