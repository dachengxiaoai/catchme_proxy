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
    final isBeginner = appState.userExperienceMode == UserExperienceMode.beginner;
    final isAutoMode = appState.autoSelectLowestLatency;
    final activeNode = isAutoMode
        ? (appState.lowestLatencyCandidateNode ?? appState.activeNode)
        : appState.activeNode;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 840;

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
                          tcpOnly: appState.connected && appState.liveLatencyTcpOnly,
                          timeoutLabel: '未响应',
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
                        isBeginner ? '加速模式选择' : '分流路由策略（全局 / 非全局）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                      Text(
                        isBeginner ? '推荐保持「智能加速」' : 'GeoSite + GeoIP 实时分流',
                        style: TextStyle(fontSize: 11, color: palette.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _SegmentedPillBar<RoutingMode>(
                    palette: palette,
                    value: appState.routingMode,
                    items: RoutingMode.values,
                    labelBuilder: (m) => isBeginner
                        ? switch (m) {
                            RoutingMode.rule => '智能加速',
                            RoutingMode.global => '全局出国',
                            RoutingMode.direct => '暂不代理',
                          }
                        : m.label,
                    iconBuilder: (m) => switch (m) {
                      RoutingMode.rule => Icons.alt_route_rounded,
                      RoutingMode.global => Icons.public_rounded,
                      RoutingMode.direct => Icons.near_me_rounded,
                    },
                    colorBuilder: (m) => switch (m) {
                      RoutingMode.rule => const Color(0xFF10B981),
                      RoutingMode.global => const Color(0xFF3B82F6),
                      RoutingMode.direct => const Color(0xFFF59E0B),
                    },
                    onChanged: (m) {
                      ctrl.setRoutingMode(m);
                      onShowToast('路由策略已切换：${m.label}（${m.subtitle}）');
                    },
                  ),
                  if (!isBeginner) ...[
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
                      iconBuilder: (m) => switch (m) {
                        InboundMode.systemProxy => Icons.lan_rounded,
                        InboundMode.tun => Icons.vpn_lock_rounded,
                      },
                      colorBuilder: (m) => switch (m) {
                        InboundMode.systemProxy => const Color(0xFF06B6D4),
                        InboundMode.tun => const Color(0xFF8B5CF6),
                      },
                      onChanged: (m) async {
                        final msg = await ctrl.setInboundMode(m);
                        onShowToast(msg);
                      },
                    ),
                  ],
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
                              isBeginner ? '自动选择最快节点' : '自动选择最低延迟线路',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isBeginner
                                  ? '开启后自动挑选延迟最低的节点，省心免手动挑线'
                                  : (appState.autoSelectAllLines
                                      ? '候选池：默认全部线路（${appState.totalAvailableLinesCount} 条）'
                                      : '候选池：已自选 ${appState.activeAutoSelectPoolCount} / ${appState.totalAvailableLinesCount} 条'),
                              style: TextStyle(fontSize: 11, color: palette.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (!isBeginner)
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
                  LayoutBuilder(
                    builder: (context, metricConstraints) {
                      final downTile = _MetricMiniTile(
                        palette: palette,
                        dotColor: palette.accentPrimary,
                        title: '实时下行',
                        value: _formatSpeed(appState.connected ? appState.downSpeedKB : 0),
                        valueColor: palette.accentPrimary,
                      );
                      final upTile = _MetricMiniTile(
                        palette: palette,
                        dotColor: palette.success,
                        title: '实时上行',
                        value: _formatSpeed(appState.connected ? appState.upSpeedKB : 0),
                        valueColor: palette.success,
                      );
                      final latencyTile = _LiveLatencyMetricTile(
                        palette: palette,
                        connected: appState.connected,
                        latencyMs: appState.liveLatencyMs,
                        probing: appState.liveLatencyProbing,
                        tcpOnly: appState.liveLatencyTcpOnly,
                        history: appState.liveLatencyHistory,
                        onTap: () async {
                          if (!appState.connected) return;
                          final delay = await ctrl.refreshLiveLatency(force: true);
                          if (delay > 0) {
                            final isTcp = ref.read(appControllerProvider).liveLatencyTcpOnly;
                            onShowToast(isTcp ? '服务器 TCP 握手正常 ($delay ms)，出口网页暂未响应' : '实时延迟：$delay ms');
                          } else {
                            onShowToast('当前线路暂未响应，建议检查节点或切换其他线路');
                          }
                        },
                      );
                      final sessionTile = _MetricMiniTile(
                        palette: palette,
                        title: '本次消耗',
                        value: '${appState.sessionTotalGB.toStringAsFixed(2)} GB',
                        valueColor: palette.textPrimary,
                      );

                      if (metricConstraints.maxWidth >= 500) {
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: downTile),
                              const SizedBox(width: 8),
                              Expanded(child: upTile),
                              const SizedBox(width: 8),
                              Expanded(child: latencyTile),
                              const SizedBox(width: 8),
                              Expanded(child: sessionTile),
                            ],
                          ),
                        );
                      }

                      return Column(
                        children: [
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: downTile),
                                const SizedBox(width: 8),
                                Expanded(child: upTile),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: latencyTile),
                                const SizedBox(width: 8),
                                Expanded(child: sessionTile),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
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
            const SizedBox(height: 16),
            _ModeUsageGuideCard(palette: palette, isBeginner: isBeginner),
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
  final IconData Function(T)? iconBuilder;
  final Color Function(T)? colorBuilder;
  final ValueChanged<T> onChanged;

  const _SegmentedPillBar({
    required this.palette,
    required this.value,
    required this.items,
    required this.labelBuilder,
    this.iconBuilder,
    this.colorBuilder,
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
          final modeColor = colorBuilder?.call(item);
          final modeIcon = iconBuilder?.call(item);
          final Gradient? activeGradient = selected
              ? (modeColor != null
                  ? LinearGradient(
                      colors: [
                        modeColor,
                        modeColor.withValues(alpha: 0.78),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : palette.brandGradient)
              : null;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(item),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  decoration: BoxDecoration(
                    gradient: activeGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (modeIcon != null) ...[
                        Icon(
                          modeIcon,
                          size: 14,
                          color: selected ? Colors.white : (modeColor ?? palette.textMuted),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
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

/// 方案一旗舰实时延迟磁贴：极简数值/TCP保底状态 + 8段延迟波动柱 + 旋转刷新图标
class _LiveLatencyMetricTile extends StatefulWidget {
  final SkinPalette palette;
  final bool connected;
  final int latencyMs;
  final bool probing;
  final bool tcpOnly;
  final List<int> history;
  final VoidCallback onTap;

  const _LiveLatencyMetricTile({
    required this.palette,
    required this.connected,
    required this.latencyMs,
    required this.probing,
    required this.tcpOnly,
    required this.history,
    required this.onTap,
  });

  @override
  State<_LiveLatencyMetricTile> createState() => _LiveLatencyMetricTileState();
}

class _LiveLatencyMetricTileState extends State<_LiveLatencyMetricTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.probing) _spinCtrl.repeat();
  }

  @override
  void didUpdateWidget(covariant _LiveLatencyMetricTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.probing && !_spinCtrl.isAnimating) {
      _spinCtrl.repeat();
    } else if (!widget.probing && _spinCtrl.isAnimating) {
      _spinCtrl.stop();
      _spinCtrl.reset();
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bool isMeasuring = widget.connected && widget.latencyMs == -1;
    final bool isFailed = widget.connected && widget.latencyMs <= -2;

    final Color statusColor;
    final String valueText;
    if (!widget.connected) {
      statusColor = p.textMuted;
      valueText = '--';
    } else if (widget.latencyMs > 0 && widget.tcpOnly) {
      statusColor = p.warning;
      valueText = 'TCP ${widget.latencyMs}ms';
    } else if (widget.latencyMs > 0) {
      statusColor = widget.latencyMs < 120
          ? p.success
          : (widget.latencyMs < 240 ? p.warning : p.danger);
      valueText = '${widget.latencyMs} ms';
    } else if (isMeasuring) {
      statusColor = p.accentPrimary;
      valueText = '测速中';
    } else {
      statusColor = p.danger;
      valueText = '未响应';
    }

    final String tooltipMsg = !widget.connected
        ? '未连接代理'
        : (widget.tcpOnly
            ? '代理出口网页未响应，当前显示服务器 TCP 握手延迟（点击重新测速）'
            : (isFailed ? '当前线路未响应（点击右侧刷新按钮立即重测）' : '实时延迟波动（点击立即重新测速）'));

    final List<int> bars = List<int>.filled(8, 0);
    final int offset = 8 - widget.history.length.clamp(0, 8);
    for (int i = 0; i < widget.history.length && i < 8; i++) {
      bars[offset + i] = widget.history[i];
    }

    return Tooltip(
      message: tooltipMsg,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.connected ? widget.onTap : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: p.bgPrimary,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isFailed ? p.danger.withValues(alpha: 0.45) : p.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '实时延迟',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ),
                  if (widget.connected)
                    RotationTransition(
                      turns: _spinCtrl,
                      child: Icon(
                        Icons.refresh_rounded,
                        size: 14,
                        color: (widget.probing || isFailed) ? statusColor : p.textMuted,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                valueText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'monospace',
                  color: statusColor,
                ),
              ),
              const SizedBox(height: 5),
              SizedBox(
                height: 10,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(8, (idx) {
                    final sample = bars[idx];
                    final double frac;
                    final Color barColor;
                    if (!widget.connected || sample == 0) {
                      frac = 0.25;
                      barColor = p.borderSubtle;
                    } else if (sample < 0) {
                      frac = 1.0;
                      barColor = p.danger.withValues(alpha: 0.75);
                    } else {
                      frac = (sample / 320.0).clamp(0.28, 1.0);
                      barColor = sample < 120
                          ? p.success
                          : (sample < 240 ? p.warning : p.danger);
                    }
                    return Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: 10.0 * frac,
                          margin: EdgeInsets.only(right: idx == 7 ? 0 : 2.5),
                          decoration: BoxDecoration(
                            color: barColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeUsageGuideCard extends StatelessWidget {
  final SkinPalette palette;
  final bool isBeginner;

  const _ModeUsageGuideCard({
    required this.palette,
    required this.isBeginner,
  });

  @override
  Widget build(BuildContext context) {
    final steps = isBeginner
        ? const [
            ('1. 导入订阅', '点击左下角「导入订阅 / 扫码识图」，粘贴订阅链接或二维码即可自动识别节点。'),
            ('2. 一键加速', '点击左侧圆环大按钮开启连接；日常推荐保持「智能加速」（国内直连、海外自动加速）。'),
            ('3. 后台快捷切换', '关闭窗口后程序留在托盘，右键托盘图标或悬浮网速条可随时切模式；需要 TUN/规则时可在左下角切到「大佬模式」。'),
          ]
        : const [
            ('系统代理 vs TUN 虚拟网卡', '系统代理免管理员即开即用（覆盖浏览器及主流客户端）；TUN 可接管命令行、终端与端游 UDP，桌面端需管理员/Root 权限。'),
            ('路由优先级与热切换', '规则命中顺序：内网 CIDR > 自定义规则 > .cn 后缀 & geosite-cn > geoip-cn > PROXY 兜底；切换模式会自动清理旧长连接立即生效。'),
            ('自动优选与链式代理', '可在「配置线路」中限定低延迟自动切换候选池，或在节点页组合前置中转与落地节点。'),
          ];

    final headerRow = Row(
      children: [
        Icon(
          isBeginner ? Icons.auto_awesome_rounded : Icons.menu_book_rounded,
          size: 16,
          color: palette.accentPrimary,
        ),
        const SizedBox(width: 8),
        Text(
          isBeginner ? '小白 3 步快速上手指引' : '大佬进阶操作指引',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: palette.textPrimary,
          ),
        ),
      ],
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: steps
          .map(
            (item) => Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(top: 6, right: 8),
                    decoration: BoxDecoration(
                      color: palette.accentPrimary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(fontSize: 12, height: 1.45, color: palette.textMuted),
                        children: [
                          TextSpan(
                            text: '${item.$1}：',
                            style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary),
                          ),
                          TextSpan(text: item.$2),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );

    if (isBeginner) {
      return GlassCard(
        palette: palette,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            headerRow,
            body,
          ],
        ),
      );
    }

    return GlassCard(
      palette: palette,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          iconColor: palette.textMuted,
          collapsedIconColor: palette.textMuted,
          title: headerRow,
          children: [body],
        ),
      ),
    );
  }
}
