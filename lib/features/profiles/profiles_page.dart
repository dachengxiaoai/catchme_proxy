import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';

class ProfilesPage extends ConsumerWidget {
  final SkinPalette palette;
  final VoidCallback onOpenImportModal;
  final void Function(String message) onShowToast;

  const ProfilesPage({
    super.key,
    required this.palette,
    required this.onOpenImportModal,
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
                  '订阅仓库与多源导入 (${appState.profiles.length})',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '自动解析 Subscription-Userinfo 响应头展示套餐已用流量、总额度与剩余天数',
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: palette.brandGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: ElevatedButton.icon(
                onPressed: onOpenImportModal,
                icon: const Icon(Icons.qr_code_2_rounded, size: 17, color: Colors.white),
                label: const Text(
                  '导入订阅 / 二维码扫码',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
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
        const SizedBox(height: 16),
        ...appState.profiles.map((profile) {
          final pct = (profile.usageRatio * 100).round();
          final days = profile.remainingDays;
          final warn = pct >= 85 || (days != null && days <= 7);
          final nodeCount = appState.nodes.where((n) => n.profileId == profile.id).length;

          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: GlassCard(
              palette: palette,
              highlighted: profile.active,
              padding: const EdgeInsets.all(20),
              onTap: () {
                ctrl.activateProfile(profile.id);
                onShowToast('已切换激活订阅：${profile.name}');
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  profile.name,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                if (profile.active)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                    decoration: BoxDecoration(
                                      gradient: palette.brandGradient,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      '当前激活',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${profile.sourceFormat} · 关联 $nodeCount 个节点',
                              style: TextStyle(fontSize: 12, color: palette.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              final msg = await ctrl.refreshProfile(profile.id);
                              onShowToast(msg);
                            },
                            icon: Icon(Icons.sync_rounded, size: 15, color: palette.textPrimary),
                            label: Text('更新订阅', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: palette.borderSubtle),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          IconButton(
                            tooltip: '编辑订阅',
                            onPressed: () => _showEditProfileDialog(context, ref, profile),
                            icon: Icon(Icons.edit_outlined, size: 18, color: palette.textMuted),
                          ),
                          IconButton(
                            tooltip: '删除订阅',
                            onPressed: () => _confirmDeleteProfile(context, ref, profile, nodeCount),
                            icon: Icon(Icons.delete_outline_rounded, size: 18, color: palette.danger),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '已用 ${profile.usedGB.toStringAsFixed(1)} GB / ${profile.totalGB.toStringAsFixed(0)} GB ($pct%)',
                        style: TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                          color: palette.textPrimary,
                        ),
                      ),
                      Text(
                        days != null ? '$days 天后到期' : '长期有效',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: warn ? FontWeight.w700 : FontWeight.w500,
                          color: warn ? palette.warning : palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: profile.usageRatio,
                      minHeight: 8,
                      backgroundColor: palette.bgPrimary,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        warn ? palette.warning : palette.accentPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  void _showEditProfileDialog(BuildContext context, WidgetRef ref, SubscriptionProfile profile) {
    final nameCtrl = TextEditingController(text: profile.name);
    final urlCtrl = TextEditingController(text: profile.url ?? '');
    final p = palette;

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: p.surfaceSolid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: p.borderStrong),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('编辑订阅信息', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textPrimary)),
                const SizedBox(height: 14),
                Text('订阅名称', style: TextStyle(fontSize: 12, color: p.textMuted)),
                const SizedBox(height: 6),
                TextField(
                  controller: nameCtrl,
                  style: TextStyle(fontSize: 12, color: p.textPrimary),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: p.bgPrimary,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: p.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: p.accentPrimary),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text('订阅地址 URL', style: TextStyle(fontSize: 12, color: p.textMuted)),
                const SizedBox(height: 6),
                TextField(
                  controller: urlCtrl,
                  maxLines: 2,
                  style: TextStyle(fontSize: 12, fontFamily: 'monospace', color: p.textPrimary),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: p.bgPrimary,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: p.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: p.accentPrimary),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text('取消', style: TextStyle(color: p.textMuted)),
                    ),
                    const SizedBox(width: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(gradient: p.brandGradient, borderRadius: BorderRadius.circular(12)),
                      child: ElevatedButton(
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          final msg = await ref.read(appControllerProvider.notifier).updateProfile(
                                profileId: profile.id,
                                name: nameCtrl.text,
                                url: urlCtrl.text,
                              );
                          onShowToast(msg);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                        ),
                        child: const Text('保存修改', style: TextStyle(color: Colors.white, fontSize: 12)),
                      ),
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

  void _confirmDeleteProfile(
    BuildContext context,
    WidgetRef ref,
    SubscriptionProfile profile,
    int nodeCount,
  ) {
    final p = palette;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surfaceSolid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.borderStrong),
        ),
        title: Text('确认删除订阅？', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textPrimary)),
        content: Text(
          '将删除订阅「${profile.name}」及其关联的 $nodeCount 个节点（您手动添加的自建节点不受影响）。',
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('取消', style: TextStyle(color: p.textMuted)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              final msg = await ref.read(appControllerProvider.notifier).deleteProfile(profile.id);
              onShowToast(msg);
            },
            style: ElevatedButton.styleFrom(backgroundColor: p.danger),
            child: const Text('确认删除', style: TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
