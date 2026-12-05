import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';

/// 链式代理配置区：前置代理(入口/中转) → 落地代理(出口)，支持增删改查与单条/批量测速
class ChainProxySection extends ConsumerWidget {
  final SkinPalette palette;
  final String searchQuery;
  final void Function(String message) onShowToast;

  const ChainProxySection({
    super.key,
    required this.palette,
    this.searchQuery = '',
    required this.onShowToast,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    final p = palette;

    String nodeLabel(String id, String key) {
      if (id == ProxyChain.autoBestId) return '⚡ 自动选优组';
      return ProxyChain.resolveNode(appState.nodes, id, key)?.name ?? '（节点已失效）';
    }

    final q = searchQuery.trim().toLowerCase();
    final filteredChains = q.isEmpty
        ? appState.chains
        : appState.chains.where((c) {
            final front = nodeLabel(c.frontNodeId, c.frontKey).toLowerCase();
            final land = nodeLabel(c.landingNodeId, c.landingKey).toLowerCase();
            return c.name.toLowerCase().contains(q) || front.contains(q) || land.contains(q);
          }).toList();

    return GlassCard(
      palette: p,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.link_rounded, size: 18, color: p.accentPrimary),
                      const SizedBox(width: 6),
                      Text(
                        '链式代理 (${filteredChains.length})',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '流量路径：本机 → 前置代理 → 落地代理 → 目标网站，最终出口 IP 为落地节点',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
              DecoratedBox(
                decoration: BoxDecoration(gradient: p.brandGradient, borderRadius: BorderRadius.circular(12)),
                child: ElevatedButton.icon(
                  onPressed: () => _showChainEditorDialog(context, ref),
                  icon: const Icon(Icons.add_link_rounded, size: 16, color: Colors.white),
                  label: const Text(
                    '新建链式代理',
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
          if (filteredChains.isNotEmpty) const SizedBox(height: 14),
          ...filteredChains.map((c) {
            final selected = appState.selectedNodeId == c.id;
            final latency = appState.chainLatency[c.id];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassCard(
                palette: p,
                highlighted: selected,
                borderRadius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () {
                  ctrl.selectNode(c.id);
                  onShowToast('已切换至链式代理：${c.name}');
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '⛓ ${c.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _hopPill('前置', nodeLabel(c.frontNodeId, c.frontKey), p.warning),
                              Icon(Icons.arrow_forward_rounded, size: 14, color: p.textMuted),
                              _hopPill('落地', nodeLabel(c.landingNodeId, c.landingKey), p.success),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    latency == null
                        ? Text('待测速', style: TextStyle(fontSize: 11, color: p.textMuted))
                        : SignalLatencyBadge(latencyMs: latency, palette: p),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '测试该链路延迟',
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        onShowToast('正在测试链式代理「${c.name}」...');
                        final msg = await ctrl.testSingleChain(c.id);
                        onShowToast(msg);
                      },
                      icon: Icon(Icons.speed_rounded, size: 18, color: p.accentPrimary),
                    ),
                    IconButton(
                      tooltip: '编辑链式代理',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showChainEditorDialog(context, ref, editing: c),
                      icon: Icon(Icons.edit_outlined, size: 18, color: p.textMuted),
                    ),
                    IconButton(
                      tooltip: '删除链式代理',
                      visualDensity: VisualDensity.compact,
                      onPressed: () async => onShowToast(await ctrl.removeChain(c.id)),
                      icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.danger),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _hopPill(String role, String name, Color tint) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$role · $name',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: tint),
      ),
    );
  }

  void _showChainEditorDialog(BuildContext context, WidgetRef ref, {ProxyChain? editing}) {
    final p = palette;
    final nodes = ref
        .read(appControllerProvider)
        .nodes
        .where((n) => !n.server.endsWith('.example.com'))
        .toList();
    if (nodes.isEmpty) {
      onShowToast('请先导入订阅或添加节点');
      return;
    }

    String frontId = ProxyChain.autoBestId;
    if (editing != null && editing.frontNodeId != ProxyChain.autoBestId) {
      frontId = ProxyChain.resolveNode(nodes, editing.frontNodeId, editing.frontKey)?.id ?? nodes.first.id;
    }
    String landingId = editing != null
        ? (ProxyChain.resolveNode(nodes, editing.landingNodeId, editing.landingKey)?.id ?? nodes.first.id)
        : nodes.first.id;

    final nameCtrl = TextEditingController(text: editing?.name ?? '');

    Widget dropdown({
      required String label,
      required String hint,
      required String value,
      required List<DropdownMenuItem<String>> items,
      required ValueChanged<String> onChanged,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary)),
          const SizedBox(height: 2),
          Text(hint, style: TextStyle(fontSize: 11, color: p.textMuted)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: p.bgPrimary,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.borderSubtle),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                dropdownColor: p.surfaceSolid,
                menuMaxHeight: 360,
                items: items,
                onChanged: (v) {
                  if (v != null) onChanged(v);
                },
              ),
            ),
          ),
        ],
      );
    }

    DropdownMenuItem<String> nodeItem(ProxyNode n) => DropdownMenuItem(
          value: n.id,
          child: Text(
            '${n.name}  ·  ${n.protocolBadge}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: p.textPrimary),
          ),
        );

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Dialog(
          backgroundColor: p.surfaceSolid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: p.borderStrong),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      editing == null ? '新建链式代理' : '编辑链式代理',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '典型用途：用机场高速节点做前置中转，连接自建/住宅 IP 落地节点，获得稳定且干净的出口 IP。',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                    const SizedBox(height: 16),
                    dropdown(
                      label: '① 前置代理（入口 / 中转）',
                      hint: '本机先连接到这个节点',
                      value: frontId,
                      items: [
                        DropdownMenuItem(
                          value: ProxyChain.autoBestId,
                          child: Text(
                            '⚡ 自动选优组（自动选择延迟最低的节点）',
                            style: TextStyle(fontSize: 12, color: p.textPrimary),
                          ),
                        ),
                        ...nodes.map(nodeItem),
                      ],
                      onChanged: (v) => setS(() => frontId = v),
                    ),
                    const SizedBox(height: 14),
                    dropdown(
                      label: '② 落地代理（出口）',
                      hint: '经由前置节点连接到此节点，网站看到的是它的 IP',
                      value: landingId,
                      items: nodes.map(nodeItem).toList(),
                      onChanged: (v) => setS(() => landingId = v),
                    ),
                    const SizedBox(height: 14),
                    Text('名称（可选）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameCtrl,
                      style: TextStyle(fontSize: 12, color: p.textPrimary),
                      decoration: InputDecoration(
                        hintText: '例如：香港中转 → 美国住宅',
                        hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                        filled: true,
                        fillColor: p.bgPrimary,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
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
                    if (frontId == landingId) ...[
                      const SizedBox(height: 10),
                      Text('前置与落地不能是同一个节点', style: TextStyle(fontSize: 12, color: p.danger)),
                    ],
                    const SizedBox(height: 18),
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
                            onPressed: frontId == landingId
                                ? null
                                : () async {
                                    Navigator.of(ctx).pop();
                                    final ctrl = ref.read(appControllerProvider.notifier);
                                    final msg = editing == null
                                        ? await ctrl.addChain(
                                            name: nameCtrl.text,
                                            frontNodeId: frontId,
                                            landingNodeId: landingId,
                                          )
                                        : await ctrl.updateChain(
                                            chainId: editing.id,
                                            name: nameCtrl.text,
                                            frontNodeId: frontId,
                                            landingNodeId: landingId,
                                          );
                                    onShowToast(msg);
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                            ),
                            child: Text(
                              editing == null ? '保存并启用' : '保存修改',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
