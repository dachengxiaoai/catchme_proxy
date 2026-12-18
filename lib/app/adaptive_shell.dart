import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/models/proxy_models.dart';
import '../core/state/app_controller.dart';
import '../core/updater/app_updater.dart';
import '../core/updater/update_task_controller.dart';
import '../features/commercial_v2/store_v2_page.dart';
import '../features/connections/connections_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/profiles/import_modal_sheet.dart';
import '../features/profiles/profiles_page.dart';
import '../features/proxies/proxies_page.dart';
import '../features/rules_settings/settings_page.dart';
import '../features/updater/update_dialog.dart';
import 'theme/skin_tokens.dart';

/// 四端自适应旗舰应用外壳：
/// - 桌面宽屏 (Windows / macOS / 平板横屏 >= 760px)：毛玻璃左侧导航栏 + 顶部皮肤/形态快捷栏
/// - 移动竖屏 (iOS / Android < 760px)：顶部灵动状态胶囊栏 + 底部悬浮毛玻璃胶囊导航栏
class AdaptiveProxyShell extends ConsumerStatefulWidget {
  const AdaptiveProxyShell({super.key});

  @override
  ConsumerState<AdaptiveProxyShell> createState() => _AdaptiveProxyShellState();
}

class _AdaptiveProxyShellState extends ConsumerState<AdaptiveProxyShell> {
  static const MethodChannel _windowChannel = MethodChannel('com.catchme.proxy/window');
  int _activeIndex = 0;
  bool _closeDialogShowing = false;
  bool _updateDialogShownOnLaunch = false;

  @override
  void initState() {
    super.initState();
    _windowChannel.setMethodCallHandler((call) async {
      if (call.method == 'onCloseRequested') {
        _showCloseChoiceDialog();
      } else if (call.method == 'onTrayExitRequested') {
        await _performFullExit();
      } else if (call.method == 'onTrayToggleConnection') {
        unawaited(ref.read(appControllerProvider.notifier).toggleConnection());
      } else if (call.method == 'onTraySetRoutingMode') {
        final modeName = call.arguments as String?;
        final mode = RoutingMode.values.where((m) => m.name == modeName).firstOrNull;
        if (mode != null) {
          unawaited(ref.read(appControllerProvider.notifier).setRoutingMode(mode));
        }
      } else if (call.method == 'onTraySetInboundMode') {
        final modeName = call.arguments as String?;
        final mode = InboundMode.values.where((m) => m.name == modeName).firstOrNull;
        if (mode != null) {
          unawaited(ref.read(appControllerProvider.notifier).setInboundMode(mode));
        }
      } else if (call.method == 'onSystemWake') {
        final source = (call.arguments as String?) ?? 'system_wake';
        unawaited(ref.read(appControllerProvider.notifier).handleSystemWake(source: source));
      }
    });
    Future.delayed(const Duration(seconds: 3), _runAutoUpdateCheck);
  }

  Future<void> _runAutoUpdateCheck() async {
    if (!mounted || _updateDialogShownOnLaunch) return;
    final state = ref.read(appControllerProvider);
    if (!state.autoCheckUpdate) return;
    final res = await ref.read(appControllerProvider.notifier).checkForUpdates(silent: true);
    if (!mounted || !res.hasUpdate || res.manifest == null) return;
    final latestState = ref.read(appControllerProvider);
    final manifest = res.manifest!;
    if (!manifest.forceUpdate && manifest.version == latestState.skippedUpdateVersion) {
      return;
    }
    _updateDialogShownOnLaunch = true;
    await UpdateDialog.show(
      context,
      palette: SkinPalette.of(latestState.skin),
      checkResult: res,
      onShowToast: _showToast,
    );
  }

  Future<void> _performFullExit() async {
    await ref.read(appControllerProvider.notifier).shutdownForExit();
    try {
      await _windowChannel.invokeMethod('exitApp');
    } catch (_) {}
  }

  void _showCloseChoiceDialog() {
    if (!mounted || _closeDialogShowing) return;
    _closeDialogShowing = true;
    final palette = SkinPalette.of(ref.read(appControllerProvider).skin);

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: palette.surfaceSolid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: palette.borderStrong),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: palette.brandGradient,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.power_settings_new_rounded, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '关闭窗口提示',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: palette.textPrimary,
                            ),
                          ),
                          Text(
                            '请选择最小化到后台托盘运行，或完全退出程序',
                            style: TextStyle(fontSize: 11, color: palette.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: palette.brandGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      try {
                        await _windowChannel.invokeMethod('hideToTray');
                      } catch (_) {}
                    },
                    icon: const Icon(Icons.minimize_rounded, size: 17, color: Colors.white),
                    label: const Text(
                      '关闭页面并保留后台运行（最小化到托盘）',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    await _performFullExit();
                  },
                  icon: Icon(Icons.exit_to_app_rounded, size: 17, color: palette.danger),
                  label: Text(
                    '完全退出程序（断开代理并还原网络）',
                    style: TextStyle(color: palette.danger, fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: palette.danger.withValues(alpha: 0.45)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => _closeDialogShowing = false);
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 420,
          duration: const Duration(milliseconds: 2300),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          content: Text(message, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      );
  }

  void _openImportDialog(SkinPalette palette) {
    showDialog<void>(
      context: context,
      builder: (_) => ImportModalSheet(
        palette: palette,
        onShowToast: _showToast,
      ),
    );
  }

  Color _resolveModeColor(ProxyAppState appState) {
    if (!appState.connected) return const Color(0xFF64748B);
    return switch (appState.routingMode) {
      RoutingMode.rule => const Color(0xFF10B981),
      RoutingMode.global => const Color(0xFF3B82F6),
      RoutingMode.direct => const Color(0xFFF59E0B),
    };
  }

  IconData _resolveModeIcon(ProxyAppState appState) {
    if (!appState.connected) return Icons.pause_circle_outline_rounded;
    return switch (appState.routingMode) {
      RoutingMode.rule => Icons.alt_route_rounded,
      RoutingMode.global => Icons.public_rounded,
      RoutingMode.direct => Icons.near_me_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    final updateTask = ref.watch(updateTaskProvider);
    final palette = SkinPalette.of(appState.skin);
    final modeColor = _resolveModeColor(appState);
    final modeIcon = _resolveModeIcon(appState);

    final isBeginner = appState.userExperienceMode == UserExperienceMode.beginner;
    final navDestinations = [
      (Icons.bolt_rounded, '加速仪表盘', '加速', 'dashboard'),
      (Icons.public_rounded, isBeginner ? '节点选择' : '全协议节点', '节点', 'proxies'),
      (Icons.layers_rounded, isBeginner ? '导入订阅' : '订阅与扫码', '订阅', 'profiles'),
      if (!isBeginner) (Icons.timeline_rounded, '实时连接流', '连接', 'connections'),
      (Icons.shield_outlined, isBeginner ? '基础设置' : '防泄漏设置', '设置', 'settings'),
      if (appState.edition == ProductEdition.v2Commercial)
        (Icons.workspace_premium_rounded, '会员套餐库', '会员', 'store'),
    ];

    final safeIdx = _activeIndex >= navDestinations.length ? 0 : _activeIndex;
    final activeKey = navDestinations[safeIdx].$4;

    final Widget activePage = switch (activeKey) {
      'dashboard' => DashboardPage(
          palette: palette,
          onJumpToProxies: () => setState(() => _activeIndex = 1),
          onJumpToStore: () {
            final storeIdx = navDestinations.indexWhere((d) => d.$4 == 'store');
            if (storeIdx >= 0) setState(() => _activeIndex = storeIdx);
          },
          onShowToast: _showToast,
        ),
      'proxies' => ProxiesPage(palette: palette, onShowToast: _showToast),
      'profiles' => ProfilesPage(
          palette: palette,
          onOpenImportModal: () => _openImportDialog(palette),
          onShowToast: _showToast,
        ),
      'connections' => ConnectionsPage(palette: palette, onShowToast: _showToast),
      'settings' => SettingsPage(palette: palette, onShowToast: _showToast),
      _ => StoreV2Page(palette: palette, onShowToast: _showToast),
    };

    return Scaffold(
      backgroundColor: palette.bgPrimary,
      body: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.75, -0.8),
            radius: 1.3,
            colors: [
              palette.accentGlow,
              palette.bgPrimary,
              palette.bgSecondary,
            ],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 860;
              final double sidebarWidth = constraints.maxWidth >= 1080 ? 244 : 224;
              final double contentPadding = constraints.maxWidth >= 1120 ? 28 : 20;

              if (isDesktop) {
                return Row(
                  children: [
                    // 左侧桌面端毛玻璃导航栏（垂直空间不足时自动滚动，避免溢出变形）
                    Container(
                      width: sidebarWidth,
                      decoration: BoxDecoration(
                        color: palette.bgPrimary.withValues(alpha: 0.72),
                        border: Border(right: BorderSide(color: palette.borderSubtle)),
                      ),
                      child: LayoutBuilder(
                        builder: (context, sideConstraints) {
                          return SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: (sideConstraints.maxHeight - 32).clamp(0.0, double.infinity),
                              ),
                              child: IntrinsicHeight(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                          Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      modeColor,
                                      modeColor.withValues(alpha: 0.72),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: modeColor.withValues(alpha: 0.35),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Icon(modeIcon, color: Colors.white, size: 21),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '你追我呀',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900,
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      'sing-box 全协议内核 · v${AppVersionInfo.currentVersion}',
                                      style: TextStyle(fontSize: 11, color: palette.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: modeColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: modeColor.withValues(alpha: 0.38)),
                            ),
                            child: Row(
                              children: [
                                Icon(modeIcon, size: 15, color: modeColor),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    appState.connected ? appState.routingMode.label : '待命未连接',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: modeColor,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (appState.inboundMode == InboundMode.tun
                                            ? const Color(0xFF8B5CF6)
                                            : const Color(0xFF06B6D4))
                                        .withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    appState.inboundMode == InboundMode.tun ? 'TUN' : '代理',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: appState.inboundMode == InboundMode.tun
                                          ? const Color(0xFF8B5CF6)
                                          : const Color(0xFF06B6D4),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          ...List.generate(navDestinations.length, (i) {
                            final item = navDestinations[i];
                            final selected = safeIdx == i;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: GestureDetector(
                                onTap: () => setState(() => _activeIndex = i),
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                    decoration: BoxDecoration(
                                      gradient: selected ? palette.brandGradient : null,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          item.$1,
                                          size: 19,
                                          color: selected ? Colors.white : palette.textMuted,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            item.$2,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                              color: selected ? Colors.white : palette.textMuted,
                                            ),
                                          ),
                                        ),
                                        if (item.$4 == 'settings' && appState.availableUpdate?.hasUpdate == true)
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: selected ? Colors.white : palette.accentPrimary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                          const Spacer(),
                          // 小白极简 / 大佬专业模式切换器
                          _ExperienceModeStrip(
                            palette: palette,
                            currentMode: appState.userExperienceMode,
                            onSelectMode: (mode) {
                              ctrl.setUserExperienceMode(mode);
                              setState(() => _activeIndex = 0);
                              _showToast('已切换至${mode.label}');
                            },
                          ),
                          const SizedBox(height: 10),
                          // 皮肤快速切换器
                          _SkinSwitcherStrip(
                            palette: palette,
                            currentSkin: appState.skin,
                            onSelectSkin: ctrl.setSkin,
                          ),
                          const SizedBox(height: 10),
                          // V1 / V2 形态切换开关
                          GestureDetector(
                            onTap: () {
                              final next = appState.edition == ProductEdition.v1Standalone
                                  ? ProductEdition.v2Commercial
                                  : ProductEdition.v1Standalone;
                              ctrl.setEdition(next);
                              _showToast(
                                next == ProductEdition.v2Commercial
                                    ? '已开启 V2 商业面板融合扩展视图'
                                    : '已切换回 V1 纯净通用客户端模式',
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: palette.surfaceGlass,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: palette.borderSubtle),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    appState.edition == ProductEdition.v1Standalone
                                        ? '当前：V1 工具版'
                                        : '当前：V2 商业版',
                                    style: TextStyle(fontSize: 11, color: palette.textMuted),
                                  ),
                                  Icon(Icons.swap_horiz_rounded, size: 15, color: palette.accentPrimary),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: palette.brandGradient,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ElevatedButton.icon(
                              onPressed: () => _openImportDialog(palette),
                              icon: const Icon(Icons.add_rounded, size: 18, color: Colors.white),
                              label: const Text(
                                '导入订阅 / 扫码识图',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                padding: const EdgeInsets.symmetric(vertical: 13),
                              ),
                            ),
                          ),
                        ],
                      ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    // 右侧主内容滚动区（超宽屏居中限宽，保持黄金比例不拉扁）
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.all(contentPadding),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1240),
                            child: activePage,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }

              // 移动端视图：顶部灵动岛风胶囊顶栏 + 悬浮底部毛玻璃导航栏
              return Stack(
                children: [
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '你追我呀',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: palette.textPrimary,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: modeColor.withValues(alpha: 0.45)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(modeIcon, size: 13, color: modeColor),
                                  const SizedBox(width: 6),
                                  Text(
                                    appState.connected
                                        ? '${appState.routingMode == RoutingMode.global ? '全局' : (appState.routingMode == RoutingMode.direct ? '直连' : '规则')} · ${(appState.downSpeedKB / 1024).toStringAsFixed(1)} MB/s'
                                        : '待命未连接',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  tooltip: isBeginner ? '当前：小白模式（点此切至大佬模式）' : '当前：大佬模式（点此切至小白模式）',
                                  onPressed: () {
                                    final nextMode = isBeginner
                                        ? UserExperienceMode.expert
                                        : UserExperienceMode.beginner;
                                    ctrl.setUserExperienceMode(nextMode);
                                    setState(() => _activeIndex = 0);
                                    _showToast('已切换至${nextMode.label}');
                                  },
                                  icon: Icon(
                                    isBeginner ? Icons.auto_awesome_rounded : Icons.tune_rounded,
                                    size: 20,
                                    color: palette.accentPrimary,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '切换主题皮肤',
                                  onPressed: () {
                                    final nextIdx = (appState.skin.index + 1) % AppSkin.values.length;
                                    ctrl.setSkin(AppSkin.values[nextIdx]);
                                  },
                                  icon: Icon(Icons.palette_outlined, size: 20, color: palette.textPrimary),
                                ),
                                GestureDetector(
                                  onTap: () => _openImportDialog(palette),
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      gradient: palette.brandGradient,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.add_rounded, color: Colors.white, size: 18),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                          child: activePage,
                        ),
                      ),
                    ],
                  ),
                  // 底部悬浮毛玻璃胶囊导航栏
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 12,
                    child: GlassCard(
                      palette: palette,
                      borderRadius: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      child: Row(
                        children: List.generate(navDestinations.length, (i) {
                          final item = navDestinations[i];
                          final selected = safeIdx == i;
                          return Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _activeIndex = i),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  gradient: selected ? palette.brandGradient : null,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Icon(
                                          item.$1,
                                          size: 19,
                                          color: selected ? Colors.white : palette.textMuted,
                                        ),
                                        if (item.$4 == 'settings' && appState.availableUpdate?.hasUpdate == true)
                                          Positioned(
                                            right: -3,
                                            top: -2,
                                            child: Container(
                                              width: 7,
                                              height: 7,
                                              decoration: BoxDecoration(
                                                color: selected ? Colors.white : palette.accentPrimary,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.$3,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                        color: selected ? Colors.white : palette.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
              if (updateTask.activeCheckResult != null &&
                  (updateTask.downloading ||
                      updateTask.installing ||
                      updateTask.downloadedFile != null))
                Positioned(
                  right: 18,
                  bottom: MediaQuery.of(context).size.width >= 860 ? 18 : 88,
                  child: _BackgroundUpdatePill(
                    palette: palette,
                    task: updateTask,
                    onTap: () {
                      UpdateDialog.show(
                        context,
                        palette: palette,
                        checkResult: updateTask.activeCheckResult!,
                        onShowToast: _showToast,
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackgroundUpdatePill extends StatelessWidget {
  final SkinPalette palette;
  final UpdateTaskState task;
  final VoidCallback onTap;

  const _BackgroundUpdatePill({
    required this.palette,
    required this.task,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ver = task.activeCheckResult?.manifest?.version ?? '';
    final pct = task.progress != null ? ' ${(task.progress! * 100).round()}%' : '';
    final String label = task.installing
        ? '正在安装更新...'
        : (task.downloadedFile != null
            ? 'v$ver 已下载 · 点击安装'
            : '后台更新 v$ver$pct');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: palette.surfaceSolid.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.accentPrimary.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (task.downloading || task.installing)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: task.installing ? null : task.progress,
                    valueColor: AlwaysStoppedAnimation<Color>(palette.accentPrimary),
                  ),
                )
              else
                Icon(Icons.system_update_rounded, size: 15, color: palette.accentPrimary),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExperienceModeStrip extends StatelessWidget {
  final SkinPalette palette;
  final UserExperienceMode currentMode;
  final ValueChanged<UserExperienceMode> onSelectMode;

  const _ExperienceModeStrip({
    required this.palette,
    required this.currentMode,
    required this.onSelectMode,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.surfaceGlass,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Row(
        children: UserExperienceMode.values.map((mode) {
          final active = mode == currentMode;
          final isBeginner = mode == UserExperienceMode.beginner;
          return Expanded(
            child: GestureDetector(
              onTap: () => onSelectMode(mode),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                  decoration: BoxDecoration(
                    gradient: active ? palette.brandGradient : null,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isBeginner ? Icons.auto_awesome_rounded : Icons.tune_rounded,
                        size: 13,
                        color: active ? Colors.white : palette.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isBeginner ? '小白模式' : '大佬模式',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? Colors.white : palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _SkinSwitcherStrip extends StatelessWidget {
  final SkinPalette palette;
  final AppSkin currentSkin;
  final ValueChanged<AppSkin> onSelectSkin;

  const _SkinSwitcherStrip({
    required this.palette,
    required this.currentSkin,
    required this.onSelectSkin,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.surfaceGlass,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Row(
        children: AppSkin.values.map((skin) {
          final active = skin == currentSkin;
          return Expanded(
            child: GestureDetector(
              onTap: () => onSelectSkin(skin),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  gradient: active ? palette.brandGradient : null,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  skin.label.substring(0, 2),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? Colors.white : palette.textMuted,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
