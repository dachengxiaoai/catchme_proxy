import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/state/app_controller.dart';

class ConnectionsPage extends ConsumerWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const ConnectionsPage({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);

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
                  '实时分流连接矩阵 (${appState.connections.length})',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '透明追踪每一笔进程/域名的分流规则命中状态及实时上下行消耗',
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await ctrl.resetAllConnections();
                onShowToast('已优雅重置全部活跃长连接');
              },
              icon: Icon(Icons.cleaning_services_rounded, size: 15, color: palette.textPrimary),
              label: Text('一键重置长连接', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: palette.borderSubtle),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...appState.connections.map((conn) {
          final Color chainColor = switch (conn.chainCategory) {
            'direct' => palette.success,
            'reject' => palette.danger,
            _ => palette.accentPrimary,
          };

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              palette: palette,
              borderRadius: 18,
              padding: const EdgeInsets.all(14),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        conn.targetHost,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'monospace',
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: palette.bgPrimary,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: palette.borderSubtle),
                            ),
                            child: Text(
                              conn.processName,
                              style: TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: palette.textPrimary,
                              ),
                            ),
                          ),
                          Text(conn.networkType, style: TextStyle(fontSize: 11, color: palette.textMuted)),
                          Text(
                            '规则：${conn.matchedRule}',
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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: chainColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          conn.outboundChain,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: chainColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '↓ ${conn.formattedDownload} · ↑ ${conn.formattedUpload}',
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
        }),
      ],
    );
  }
}
