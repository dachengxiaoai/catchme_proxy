import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/state/app_controller.dart';
import 'auto_select_dialog.dart';

/// 节点页顶部：自动选择最低延迟线路开关与候选线路池配置面板
class AutoSelectSection extends ConsumerWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const AutoSelectSection({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    final p = palette;

    final enabled = appState.autoSelectLowestLatency;
    final total = appState.totalAvailableLinesCount;
    final activeCount = appState.activeAutoSelectPoolCount;
    final liveTarget = appState.autoSelectedOutboundTag ?? appState.lowestLatencyCandidateNode?.name;

    return GlassCard(
      palette: p,
      highlighted: enabled,
      padding: const EdgeInsets.all(18),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 12,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.bolt_rounded, size: 19, color: enabled ? p.accentPrimary : p.textMuted),
                    Text(
                      '自动选择最低延迟线路',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textPrimary),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: enabled ? p.brandGradient : null,
                        color: enabled ? null : p.bgPrimary,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: enabled ? Colors.transparent : p.borderSubtle),
                      ),
                      child: Text(
                        enabled
                            ? (liveTarget != null && liveTarget.isNotEmpty ? '当前优选：$liveTarget' : '已开启自动择优')
                            : '已关闭（手动线路）',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: enabled ? Colors.white : p.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  appState.autoSelectAllLines
                      ? '候选池：默认全部已存在线路（共 $total 条）· 每 2 分钟自动真连接测速并切换最低延迟出口'
                      : '候选池：已自选 $activeCount / $total 条线路 · 每 2 分钟自动真连接测速并切换最低延迟出口',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: () => AutoSelectLinesDialog.show(
                  context,
                  palette: p,
                  onShowToast: onShowToast,
                ),
                icon: Icon(Icons.tune_rounded, size: 16, color: p.accentPrimary),
                label: Text(
                  '配置切换线路 ($activeCount)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.accentPrimary),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: p.borderStrong),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(width: 10),
              Switch.adaptive(
                value: enabled,
                activeTrackColor: p.accentPrimary,
                onChanged: (v) async {
                  final msg = await ctrl.setAutoSelectLowestLatency(v);
                  onShowToast(msg);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
