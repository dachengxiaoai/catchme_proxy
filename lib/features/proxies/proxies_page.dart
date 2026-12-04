import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';
import 'chain_proxy_section.dart';

class ProxiesPage extends ConsumerWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const ProxiesPage({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);

    final List<ProxyNode> sortedNodes = [...appState.nodes];
    if (appState.sortByLatency) {
      sortedNodes.sort((a, b) {
        final la = a.latencyMs < 0 ? 999999 : a.latencyMs;
        final lb = b.latencyMs < 0 ? 999999 : b.latencyMs;
        return la.compareTo(lb);
      });
    }

    const groups = [
      ('auto', 'URL-Test 自动选优', '最低延迟'),
      ('manual', '手动指定出口', '全节点池'),
      ('ai', 'OpenAI / Claude 组', '原生IP'),
      ('stream', '流媒体 4K 解锁组', 'NF/Disney+'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '全协议节点矩阵 (${sortedNodes.length})',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '支持 VLESS-Reality / Hysteria2 / TUIC / WireGuard / SS-2022 毫秒级热切换与消耗统计',
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: ctrl.toggleSortByLatency,
                  icon: Icon(Icons.swap_vert_rounded, size: 16, color: palette.textPrimary),
                  label: Text(
                    appState.sortByLatency ? '按延迟排序中' : '延迟排序',
                    style: TextStyle(fontSize: 12, color: palette.textPrimary),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: palette.borderSubtle),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(width: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: palette.brandGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ElevatedButton.icon(
                    onPressed: appState.testingLatency
                        ? null
                        : () async {
                            onShowToast('正在并发执行 URL-Test 真连接测速...');
                            await ctrl.runUrlLatencyTests();
                            onShowToast('全部节点真连接延迟刷新完成');
                          },
                    icon: const Icon(Icons.radar_rounded, size: 16, color: Colors.white),
                    label: Text(
                      appState.testingLatency ? '并发测速中...' : 'URL-Test 真连接测速',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        // 策略组横向胶囊条
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: groups.map((g) {
              final active = appState.selectedGroup == g.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GestureDetector(
                  onTap: () => ctrl.setSelectedGroup(g.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      gradient: active ? palette.brandGradient : null,
                      color: active ? null : palette.surfaceGlass,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: active ? Colors.transparent : palette.borderSubtle,
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          g.$2,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : palette.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: active ? 0.2 : 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            g.$3,
                            style: TextStyle(
                              fontSize: 10,
                              fontFamily: 'monospace',
                              color: active ? Colors.white : palette.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        ChainProxySection(palette: palette, onShowToast: onShowToast),
        const SizedBox(height: 16),
        // 响应式双列/单列节点卡片矩阵
        LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns = constraints.maxWidth >= 640;
            final cardWidth = twoColumns ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;

            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: sortedNodes.map((node) {
                final selected = node.id == appState.selectedNodeId;
                return SizedBox(
                  width: cardWidth,
                  child: GlassCard(
                    palette: palette,
                    highlighted: selected,
                    borderRadius: 20,
                    padding: const EdgeInsets.all(14),
                    onTap: () {
                      ctrl.selectNode(node.id);
                      onShowToast('已热切换至节点：${node.name}');
                    },
                    child: Row(
                      children: [
                        RegionBadge(regionCode: node.regionCode),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                node.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${node.regionDisplayName} · ${node.server}:${node.serverPort}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: palette.textMuted,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ProtocolPill(badge: node.protocolBadge),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: palette.bgPrimary,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '消耗 ${node.consumedMB.toStringAsFixed(1)} MB',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontFamily: 'monospace',
                                        color: palette.textMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            SignalLatencyBadge(latencyMs: node.latencyMs, palette: palette),
                            const SizedBox(height: 6),
                            Text(
                              '倍率 ${node.multiplier} · 丢包 ${node.packetLossRate.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: palette.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}
