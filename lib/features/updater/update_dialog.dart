import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/state/app_controller.dart';
import '../../core/updater/app_updater.dart';
import '../../core/updater/update_task_controller.dart';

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
    return showDialog<void>(
      context: context,
      // 点击遮罩空白处不自动关闭弹窗，防止误触中断或丢失更新提示
      barrierDismissible: false,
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
  bool _expanded = false;

  Future<void> _startDownloadAndInstall() async {
    final appState = ref.read(appControllerProvider);
    await ref.read(updateTaskProvider.notifier).startDownloadAndInstall(
          checkResult: widget.checkResult,
          localProxyPort: appState.connected ? appState.mixedPort : null,
          onBeforeAppExit: () => ref.read(appControllerProvider.notifier).shutdownForExit(),
          onToast: widget.onShowToast,
        );
  }

  void _minimizeToBackground(bool isDownloading) {
    Navigator.of(context).pop();
    if (isDownloading) {
      widget.onShowToast?.call('更新将在后台继续下载并自动安装');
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

    final task = ref.watch(updateTaskProvider);
    final bool sameVersionTask = task.activeCheckResult == null ||
        task.activeCheckResult?.manifest?.version == manifest?.version;
    final bool downloading = sameVersionTask && task.downloading;
    final bool installing = sameVersionTask && task.installing;
    final int receivedBytes = sameVersionTask ? task.receivedBytes : 0;
    final int totalBytes = sameVersionTask && task.totalBytes > 0
        ? task.totalBytes
        : (asset?.size ?? 0);
    final String? statusText = sameVersionTask ? task.statusText : null;
    final String? errorText = sameVersionTask ? task.errorText : null;
    final File? downloadedFile = sameVersionTask ? task.downloadedFile : null;

    final double? progressValue = (totalBytes > 0 && (downloading || receivedBytes > 0))
        ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
        : null;

    final bool canInAppInstall = !Platform.isIOS && asset != null;
    final bool hasResumeProgress = receivedBytes > 0 && downloadedFile == null;
    final String primaryButtonLabel = downloadedFile != null
        ? '安装更新'
        : (downloading
            ? '后台下载中...'
            : (canInAppInstall
                ? (hasResumeProgress
                    ? '继续下载（断点续传）'
                    : (Platform.isAndroid ? '下载并覆盖安装' : '立即下载并自动更新'))
                : '前往下载新版本'));

    return PopScope(
      canPop: !isForce && !installing,
      child: Dialog(
        backgroundColor: palette.surfaceSolid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: palette.borderStrong),
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          constraints: BoxConstraints(
            maxWidth: _expanded ? 740 : 480,
          ),
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Text(
                              '发现新版本',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: palette.textPrimary,
                              ),
                            ),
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
                            if (isForce)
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
                  const SizedBox(width: 4),
                  // 窗口控制栏：缩小（后台更新）、放大/还原、关闭
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _WindowControlButton(
                        icon: Icons.remove_rounded,
                        tooltip: '最小化到后台更新',
                        color: palette.textMuted,
                        hoverBg: palette.borderSubtle,
                        onPressed: (isForce && !downloading)
                            ? null
                            : () => _minimizeToBackground(downloading),
                      ),
                      const SizedBox(width: 2),
                      _WindowControlButton(
                        icon: _expanded ? Icons.filter_none_rounded : Icons.crop_square_rounded,
                        tooltip: _expanded ? '还原窗口' : '放大窗口',
                        color: palette.textMuted,
                        hoverBg: palette.borderSubtle,
                        iconSize: _expanded ? 14 : 15,
                        onPressed: () => setState(() => _expanded = !_expanded),
                      ),
                      const SizedBox(width: 2),
                      _WindowControlButton(
                        icon: Icons.close_rounded,
                        tooltip: '关闭',
                        color: palette.textMuted,
                        hoverBg: palette.danger.withValues(alpha: 0.16),
                        onPressed: (isForce || installing)
                            ? null
                            : () => _minimizeToBackground(downloading),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                constraints: BoxConstraints(maxHeight: _expanded ? 400 : 190),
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
              if (downloading || installing || statusText != null || hasResumeProgress) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: installing ? null : progressValue,
                    minHeight: 7,
                    backgroundColor: palette.borderSubtle,
                    valueColor: AlwaysStoppedAnimation<Color>(palette.accentPrimary),
                  ),
                ),
                if (statusText != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    statusText,
                    style: TextStyle(fontSize: 11, color: palette.textMuted),
                  ),
                ],
              ],
              if (errorText != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: palette.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.danger.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    errorText,
                    style: TextStyle(fontSize: 11, color: palette.danger),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: (downloading || installing) ? null : palette.brandGradient,
                  color: (downloading || installing)
                      ? palette.accentPrimary.withValues(alpha: 0.25)
                      : null,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ElevatedButton.icon(
                  onPressed: (downloading || installing) ? null : _startDownloadAndInstall,
                  icon: Icon(
                    canInAppInstall ? Icons.download_rounded : Icons.open_in_new_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                  label: Text(
                    primaryButtonLabel,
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
                      if (!isForce && !downloading && !installing)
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
                      if (downloading) ...[
                        TextButton(
                          onPressed: () {
                            ref.read(updateTaskProvider.notifier).cancelDownload();
                          },
                          child: Text(
                            '暂停下载',
                            style: TextStyle(fontSize: 12, color: palette.danger),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _minimizeToBackground(true),
                          child: Text(
                            '后台更新',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: palette.accentPrimary,
                            ),
                          ),
                        ),
                      ] else if (!isForce && !installing)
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
    );
  }
}

class _WindowControlButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final Color hoverBg;
  final double iconSize;
  final VoidCallback? onPressed;

  const _WindowControlButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.hoverBg,
    this.iconSize = 17,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        hoverColor: hoverBg,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            icon,
            size: iconSize,
            color: onPressed == null ? color.withValues(alpha: 0.3) : color,
          ),
        ),
      ),
    );
  }
}
