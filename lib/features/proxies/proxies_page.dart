import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/config_compiler/singbox_config_compiler.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';
import 'auto_select_section.dart';
import 'chain_proxy_section.dart';
import 'node_editor_dialog.dart';

class ProxiesPage extends ConsumerStatefulWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const ProxiesPage({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  @override
  ConsumerState<ProxiesPage> createState() => _ProxiesPageState();
}

class _ProxiesPageState extends ConsumerState<ProxiesPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _filterScope = 'all'; // 'all' | 'local' | 'sub' | 'alive'

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _isLocalNode(ProxyNode n) =>
      n.profileId == 'local' || n.multiplier == '自建' || n.id.startsWith('manual_') || n.id.startsWith('local_');

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    final nodeTagMap = SingBoxConfigCompiler.buildUniqueTagMap(appState.realNodes);

    final query = _searchCtrl.text.trim().toLowerCase();
    final List<ProxyNode> filteredNodes = appState.nodes.where((n) {
      if (_filterScope == 'local' && !_isLocalNode(n)) return false;
      if (_filterScope == 'sub' && _isLocalNode(n)) return false;
      if (_filterScope == 'alive' && n.latencyMs <= 0) return false;
      if (query.isEmpty) return true;
      return n.name.toLowerCase().contains(query) ||
          n.server.toLowerCase().contains(query) ||
          n.regionDisplayName.toLowerCase().contains(query) ||
          n.protocolBadge.toLowerCase().contains(query);
    }).toList();

    if (appState.sortByLatency) {
      filteredNodes.sort((a, b) {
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

    const filters = [
      ('all', '全部节点'),
      ('local', '自建节点'),
      ('sub', '订阅节点'),
      ('alive', '仅看已通'),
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
                  '全协议节点矩阵 (${filteredNodes.length}/${appState.nodes.length})',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '支持全协议节点与链式代理的增删改查、实时筛选及 URL-Test 真连接测速',
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => NodeEditorDialog.show(
                    context,
                    palette: palette,
                    onShowToast: widget.onShowToast,
                  ),
                  icon: Icon(Icons.add_rounded, size: 16, color: palette.accentPrimary),
                  label: Text(
                    '新增节点',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.accentPrimary),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: palette.borderStrong),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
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
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: palette.brandGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ElevatedButton.icon(
                    onPressed: appState.testingLatency
                        ? null
                        : () async {
                            widget.onShowToast('正在并发执行节点与链式代理真连接测速...');
                            await ctrl.runUrlLatencyTests();
                            widget.onShowToast('全部节点与链式代理延迟刷新完成');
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
        const SizedBox(height: 14),
        // 策略组横向胶囊条
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: groups.map((g) {
              final active = appState.selectedGroup == g.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GestureDetector(
                  onTap: () async {
                    final msg = await ctrl.setSelectedGroup(g.$1);
                    if (g.$1 == 'auto' || g.$1 == 'manual') {
                      widget.onShowToast(msg);
                    }
                  },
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
        const SizedBox(height: 14),
        // 搜索栏 + 筛选胶囊条
        GlassCard(
          palette: palette,
          borderRadius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 12, color: palette.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search_rounded, size: 17, color: palette.textMuted),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(Icons.clear_rounded, size: 15, color: palette.textMuted),
                            onPressed: () => setState(() => _searchCtrl.clear()),
                          ),
                    hintText: '搜索节点名称、IP/域名、地区或协议...',
                    hintStyle: TextStyle(fontSize: 12, color: palette.textMuted),
                    filled: true,
                    fillColor: palette.bgPrimary,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: palette.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: palette.accentPrimary),
                    ),
                  ),
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: filters.map((f) {
                  final active = _filterScope == f.$1;
                  return GestureDetector(
                    onTap: () => setState(() => _filterScope = f.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        gradient: active ? palette.brandGradient : null,
                        color: active ? null : palette.bgPrimary,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: active ? Colors.transparent : palette.borderSubtle),
                      ),
                      child: Text(
                        f.$2,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? Colors.white : palette.textMuted,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AutoSelectSection(
          palette: palette,
          onShowToast: widget.onShowToast,
        ),
        const SizedBox(height: 14),
        ChainProxySection(
          palette: palette,
          searchQuery: _searchCtrl.text,
          onShowToast: widget.onShowToast,
        ),
        const SizedBox(height: 16),
        if (filteredNodes.isEmpty)
          GlassCard(
            palette: palette,
            padding: const EdgeInsets.all(28),
            child: Center(
              child: Text(
                '没有匹配的节点，请调整搜索关键字或筛选条件',
                style: TextStyle(fontSize: 13, color: palette.textMuted),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final twoColumns = constraints.maxWidth >= 640;
              final cardWidth = twoColumns ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;

              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: filteredNodes.map((node) {
                  final autoMatched = appState.autoSelectLowestLatency &&
                      appState.autoSelectedOutboundTag != null &&
                      nodeTagMap[node.id] == appState.autoSelectedOutboundTag;
                  final selected = (!appState.autoSelectLowestLatency && node.id == appState.selectedNodeId) ||
                      autoMatched;
                  return SizedBox(
                    width: cardWidth,
                    child: GlassCard(
                      palette: palette,
                      highlighted: selected,
                      borderRadius: 20,
                      padding: const EdgeInsets.all(14),
                      onTap: () {
                        final wasAuto = appState.autoSelectLowestLatency;
                        ctrl.selectNode(node.id);
                        widget.onShowToast(
                          wasAuto ? '已切换为手动线路：${node.name}' : '已热切换至节点：${node.name}',
                        );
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
                                    if (autoMatched)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          gradient: palette.brandGradient,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          '⚡ 自动优选',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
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
                              const SizedBox(height: 4),
                              Text(
                                '倍率 ${node.multiplier} · 丢包 ${node.packetLossRate.toStringAsFixed(1)}%',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: palette.textMuted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: '编辑节点',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    onPressed: () => NodeEditorDialog.show(
                                      context,
                                      palette: palette,
                                      editingNode: node,
                                      onShowToast: widget.onShowToast,
                                    ),
                                    icon: Icon(Icons.edit_outlined, size: 16, color: palette.textMuted),
                                  ),
                                  IconButton(
                                    tooltip: '删除节点',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    onPressed: () => _confirmDeleteNode(context, node),
                                    icon: Icon(Icons.delete_outline_rounded, size: 16, color: palette.danger),
                                  ),
                                ],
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

  void _confirmDeleteNode(BuildContext context, ProxyNode node) {
    final p = widget.palette;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surfaceSolid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.borderStrong),
        ),
        title: Text('确认删除节点？', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textPrimary)),
        content: Text(
          '将删除「${node.name}」(${node.server}:${node.serverPort})，此操作不可恢复。',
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
              final msg = await ref.read(appControllerProvider.notifier).deleteNode(node.id);
              widget.onShowToast(msg);
            },
            style: ElevatedButton.styleFrom(backgroundColor: p.danger),
            child: const Text('确认删除', style: TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
