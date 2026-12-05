import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';
import '../proxies/auto_select_dialog.dart';
import 'widgets/bezier_traffic_chart.dart';
import 'widgets/power_orb_button.dart';

class DashboardPage extends ConsumerWidget {
  final SkinPalette palette;
  final VoidCallback onJumpToProxies;
  final VoidCallback onJumpToStore;
  final void Function(String message) onShowToast;

  const DashboardPage({
    super.key,
    required this.palette,
    required this.onJumpToProxies,
    required this.onJumpToStore,
    required this.onShowToast,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    final isAutoMode = appState.autoSelectLowestLatency;
    final activeNode = isAutoMode
        ? (appState.lowestLatencyCandidateNode ?? appState.activeNode)
        : appState.activeNode;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 780;

        final heroPanel = GlassCard(
          palette: palette,
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: palette.bgPrimary,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: palette.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: appState.connected ? palette.success : palette.textMuted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          appState.connected
                              ? (appState.inboundMode == InboundMode.tun ? 'TUN 内核级接管中' : '系统代理已挂载')
                              : '网络待命状态',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'Fake-IP ${appState.fakeIpEnabled ? "ON" : "OFF"}',
                    style: TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              PowerOrbButton(
                connected: appState.connected,
                connecting: appState.connecting,
                palette: palette,
                onTap: () async {
                  final msg = await ctrl.toggleConnection();
                  onShowToast(msg);
                },
              ),
              const SizedBox(height: 12),
              Text(
                appState.connected ? _formatUptime(appState.uptimeSeconds) : '00:00:00',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'monospace',
                  letterSpacing: 1.2,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                appState.connected
                    ? '出口安全检测：原生住宅级隧道 · 解锁 AI 与流媒体'
                    : '当前处于本地直连网络，未经过代理隧道',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: palette.textMuted),
              ),
              const SizedBox(height: 18),
              if (activeNode != null)
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: onJumpToProxies,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.bgPrimary,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: palette.borderStrong),
                    ),
                    child: Row(
                      children: [
                        RegionBadge(regionCode: activeNode.regionCode),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isAutoMode
                                    ? '自动选择最低延迟 · 候选 ${appState.activeAutoSelectPoolCount} 条线路 · 点击管理'
                                    : '当前生效节点 · 点击切换',
                                style: TextStyle(fontSize: 11, color: palette.textMuted),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                isAutoMode
                                    ? '⚡ 自动优选 · ${appState.autoSelectedOutboundTag ?? activeNode.name}'
                                    : activeNode.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SignalLatencyBadge(
                          latencyMs: appState.connected ? appState.liveLatencyMs : activeNode.latencyMs,
                          measuring: appState.connected && appState.liveLatencyMs == -1,
                          palette: palette,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );

        final controlsAndTelemetry = Column(
          children: [
            // 模式控制面板：全局/非全局 + 系统代理/TUN
            GlassCard(
              palette: palette,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '分流路由策略（全局 / 非全局）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                      Text(
                        'GeoSite + GeoIP 实时分流',
                        style: TextStyle(fontSize: 11, color: palette.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _SegmentedPillBar<RoutingMode>(
                    palette: palette,
                    value: appState.routingMode,
                    items: RoutingMode.values,
                    labelBuilder: (m) => m.label,
                    onChanged: (m) {
                      ctrl.setRoutingMode(m);
                      onShowToast('路由策略已切换：${m.label}（${m.subtitle}）');
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '系统流量接管引擎',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                      Text(
                        'TUN 接管命令行与全端游 UDP',
                        style: TextStyle(fontSize: 11, color: palette.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _SegmentedPillBar<InboundMode>(
                    palette: palette,
                    value: appState.inboundMode,
                    items: InboundMode.values,
                    labelBuilder: (m) => m.label,
                    onChanged: (m) async {
                      final msg = await ctrl.setInboundMode(m);
                      onShowToast(msg);
                    },
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: palette.borderSubtle),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '自动选择最低延迟线路',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              appState.autoSelectAllLines
                                  ? '候选池：默认全部线路（${appState.totalAvailableLinesCount} 条）'
                                  : '候选池：已自选 ${appState.activeAutoSelectPoolCount} / ${appState.totalAvailableLinesCount} 条',
                              style: TextStyle(fontSize: 11, color: palette.textMuted),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => AutoSelectLinesDialog.show(
                          context,
                          palette: palette,
                          onShowToast: onShowToast,
                        ),
                        icon: Icon(Icons.tune_rounded, size: 15, color: palette.accentPrimary),
                        label: Text(
                          '配置线路',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.accentPrimary),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Switch.adaptive(
                        value: isAutoMode,
                        activeTrackColor: palette.accentPrimary,
                        onChanged: (v) async {
                          final msg = await ctrl.setAutoSelectLowestLatency(v);
                          onShowToast(msg);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // 实时吞吐与流量消耗波形卡片
            GlassCard(
              palette: palette,
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _MetricMiniTile(
                          palette: palette,
                          dotColor: palette.accentPrimary,
                          title: '实时下行',
                          value: _formatSpeed(appState.connected ? appState.downSpeedKB : 0),
                          valueColor: palette.accentPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetricMiniTile(
                          palette: palette,
                          dotColor: palette.success,
                          title: '实时上行',
                          value: _formatSpeed(appState.connected ? appState.upSpeedKB : 0),
                          valueColor: palette.success,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GestureDetector(
                          onTap: () async {
                            if (!appState.connected) return;
                            onShowToast('正在测速当前线路实时延迟...');
                            final delay = await ctrl.refreshLiveLatency(force: true);
                            onShowToast(
                              delay > 0 ? '实时延迟：$delay ms' : '当前线路测速超时，建议切换其他线路或开启自动择优',
                            );
                          },
                          child: _MetricMiniTile(
                            palette: palette,
                            dotColor: !appState.connected
                                ? palette.textMuted
                                : (appState.liveLatencyMs > 0
                                    ? (appState.liveLatencyMs < 150 ? palette.success : palette.warning)
                                    : (appState.liveLatencyMs == -1 ? palette.accentPrimary : palette.danger)),
                            title: '实时延迟',
                            value: !appState.connected
                                ? '--'
                                : (appState.liveLatencyMs > 0
                                    ? '${appState.liveLatencyMs} ms'
                                    : (appState.liveLatencyMs == -1 ? '测速中' : '超时 · 点击重试')),
                            valueColor: !appState.connected
                                ? palette.textMuted
                                : (appState.liveLatencyMs > 0
                                    ? (appState.liveLatencyMs < 150 ? palette.success : palette.warning)
                                    : (appState.liveLatencyMs == -1 ? palette.accentPrimary : palette.danger)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetricMiniTile(
                          palette: palette,
                          title: '本次消耗',
                          value: '${appState.sessionTotalGB.toStringAsFixed(2)} GB',
                          valueColor: palette.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  BezierTrafficChart(
                    downHistory: appState.downHistory,
                    upHistory: appState.upHistory,
                    connected: appState.connected,
                    palette: palette,
                  ),
                ],
              ),
            ),
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (appState.edition == ProductEdition.v2Commercial) ...[
              GlassCard(
                palette: palette,
                highlighted: true,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                borderRadius: 18,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            gradient: palette.brandGradient,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'SVIP 旗舰专线',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'vip_member@catchme.io · 剩余高速流量 357.2 GB',
                          style: TextStyle(fontSize: 12, color: palette.textPrimary),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: onJumpToStore,
                      child: Text(
                        '套餐升级 / 续费 →',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.accentPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (isWide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: heroPanel),
                  const SizedBox(width: 16),
                  Expanded(flex: 7, child: controlsAndTelemetry),
                ],
              )
            else ...[
              heroPanel,
              const SizedBox(height: 16),
              controlsAndTelemetry,
            ],
          ],
        );
      },
    );
  }

  static String _formatSpeed(double kb) {
    if (kb <= 0) return '0.00 KB/s';
    if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(2)} MB/s';
    return '${kb.round()} KB/s';
  }

  static String _formatUptime(int sec) {
    final h = (sec ~/ 3600).toString().padLeft(2, '0');
    final m = ((sec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

class _SegmentedPillBar<T> extends StatelessWidget {
  final SkinPalette palette;
  final T value;
  final List<T> items;
  final String Function(T) labelBuilder;
  final ValueChanged<T> onChanged;

  const _SegmentedPillBar({
    required this.palette,
    required this.value,
    required this.items,
    required this.labelBuilder,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.bgPrimary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Row(
        children: items.map((item) {
          final selected = item == value;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(item),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  decoration: BoxDecoration(
                    gradient: selected ? palette.brandGradient : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    labelBuilder(item),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? Colors.white : palette.textMuted,
                    ),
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

class _MetricMiniTile extends StatelessWidget {
  final SkinPalette palette;
  final Color? dotColor;
  final String title;
  final String value;
  final Color valueColor;

  const _MetricMiniTile({
    required this.palette,
    this.dotColor,
    required this.title,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.bgPrimary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: palette.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              fontFamily: 'monospace',
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}
