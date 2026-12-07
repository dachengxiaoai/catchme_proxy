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
  String _filterScope = 'all'; // 'all' | 'alive' | 'sub' | 'local'
  String _selectedRegion = 'ALL';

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
    final isBeginner = appState.userExperienceMode == UserExperienceMode.beginner;
    final nodeTagMap = SingBoxConfigCompiler.buildUniqueTagMap(appState.realNodes);

    // 统计各地区数量与名称，用于地区快捷筛选栏
    final Map<String, ({String name, int count})> regionStats = {};
    int aliveCount = 0;
    for (final n in appState.nodes) {
      if (n.latencyMs > 0) aliveCount++;
      final code = n.regionCode.isNotEmpty ? n.regionCode : 'OTHER';
      final prev = regionStats[code];
      regionStats[code] = (name: n.regionDisplayName, count: (prev?.count ?? 0) + 1);
    }
    final activeRegion = (_selectedRegion != 'ALL' && regionStats.containsKey(_selectedRegion))
        ? _selectedRegion
        : 'ALL';

    final query = _searchCtrl.text.trim().toLowerCase();
    final List<ProxyNode> filteredNodes = appState.nodes.where((n) {
      final code = n.regionCode.isNotEmpty ? n.regionCode : 'OTHER';
      if (activeRegion != 'ALL' && code != activeRegion) return false;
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

    final filters = isBeginner
        ? const [
            ('all', '全部'),
            ('alive', '仅看可用'),
          ]
        : const [
            ('all', '全部'),
            ('alive', '仅看已通'),
            ('sub', '订阅节点'),
            ('local', '自建节点'),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部标题与核心快捷操作栏
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isBeginner ? '节点选择' : '全协议节点矩阵',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: palette.success.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: palette.success.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '可用 $aliveCount / 共 ${appState.nodes.length}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: palette.success,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  isBeginner
                      ? '点击任意节点即可立即切换；也可一键测速后按延迟挑最快线路'
                      : '按地区快速定位、真连接 URL-Test 测速与单节点热切换',
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!isBeginner)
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
                  icon: Icon(
                    Icons.swap_vert_rounded,
                    size: 16,
                    color: appState.sortByLatency ? palette.accentPrimary : palette.textPrimary,
                  ),
                  label: Text(
                    appState.sortByLatency ? '已按延迟排序' : '按延迟排序',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: appState.sortByLatency ? FontWeight.w700 : FontWeight.w500,
                      color: appState.sortByLatency ? palette.accentPrimary : palette.textPrimary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: appState.sortByLatency ? palette.accentPrimary : palette.borderSubtle,
                    ),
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
                            widget.onShowToast('正在并发测速，请稍候...');
                            await ctrl.runUrlLatencyTests();
                            widget.onShowToast('全部节点延迟已刷新');
                          },
                    icon: const Icon(Icons.radar_rounded, size: 16, color: Colors.white),
                    label: Text(
                      appState.testingLatency ? '测速中...' : '一键测速',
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
        // 统一搜索、范围筛选与地区快捷过滤卡片
        GlassCard(
          palette: palette,
          borderRadius: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 180, maxWidth: 360),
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
                        hintText: isBeginner ? '搜索地区或节点名称（如 香港 / 日本）...' : '搜索节点名称、IP/域名、地区或协议...',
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
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              gradient: active ? palette.brandGradient : null,
                              color: active ? null : palette.bgPrimary,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: active ? Colors.transparent : palette.borderSubtle),
                            ),
                            child: Text(
                              f.$2,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: active ? Colors.white : palette.textMuted,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              if (regionStats.length > 1) ...[
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _RegionChip(
                        palette: palette,
                        label: '全部地区 (${appState.nodes.length})',
                        active: activeRegion == 'ALL',
                        onTap: () => setState(() => _selectedRegion = 'ALL'),
                      ),
                      ...regionStats.entries.map((entry) {
                        return _RegionChip(
                          palette: palette,
                          label: '${entry.value.name} (${entry.value.count})',
                          active: activeRegion == entry.key,
                          onTap: () => setState(() => _selectedRegion = entry.key),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        AutoSelectSection(
          palette: palette,
          onShowToast: widget.onShowToast,
        ),
        if (!isBeginner) ...[
          const SizedBox(height: 14),
          ChainProxySection(
            palette: palette,
            searchQuery: _searchCtrl.text,
            onShowToast: widget.onShowToast,
          ),
        ],
        const SizedBox(height: 16),
        if (filteredNodes.isEmpty)
          GlassCard(
            palette: palette,
            padding: const EdgeInsets.all(28),
            child: Center(
              child: Column(
                children: [
                  Icon(Icons.search_off_rounded, size: 32, color: palette.textMuted),
                  const SizedBox(height: 8),
                  Text(
                    '没有匹配的节点，请清空搜索或切换地区筛选',
                    style: TextStyle(fontSize: 13, color: palette.textMuted),
                  ),
                ],
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final int columns = constraints.maxWidth >= 1040
                  ? 3
                  : (constraints.maxWidth >= 680 ? 2 : 1);

              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredNodes.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: isBeginner ? 76 : 84,
                ),
                itemBuilder: (context, index) {
                  final node = filteredNodes[index];
                  final autoMatched = appState.autoSelectLowestLatency &&
                      appState.autoSelectedOutboundTag != null &&
                      nodeTagMap[node.id] == appState.autoSelectedOutboundTag;
                  final selected =
                      (!appState.autoSelectLowestLatency && node.id == appState.selectedNodeId) ||
                          autoMatched;

                  return _NodeCard(
                    palette: palette,
                    node: node,
                    selected: selected,
                    autoMatched: autoMatched,
                    isBeginner: isBeginner,
                    onTap: () {
                      final wasAuto = appState.autoSelectLowestLatency;
                      ctrl.selectNode(node.id);
                      widget.onShowToast(
                        wasAuto ? '已切换为手动线路：${node.name}' : '已切换至节点：${node.name}',
                      );
                    },
                    onEdit: () => NodeEditorDialog.show(
                      context,
                      palette: palette,
                      editingNode: node,
                      onShowToast: widget.onShowToast,
                    ),
                    onDelete: () => _confirmDeleteNode(context, node),
                  );
                },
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

class _RegionChip extends StatelessWidget {
  final SkinPalette palette;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _RegionChip({
    required this.palette,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: active ? palette.accentPrimary.withValues(alpha: 0.16) : palette.bgPrimary,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active ? palette.accentPrimary : palette.borderSubtle,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? palette.accentPrimary : palette.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NodeCard extends StatelessWidget {
  final SkinPalette palette;
  final ProxyNode node;
  final bool selected;
  final bool autoMatched;
  final bool isBeginner;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _NodeCard({
    required this.palette,
    required this.node,
    required this.selected,
    required this.autoMatched,
    required this.isBeginner,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      palette: palette,
      highlighted: selected,
      borderRadius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: onTap,
      child: Row(
        children: [
          RegionBadge(regionCode: node.regionCode),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        node.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: palette.brandGradient,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          autoMatched ? '⚡ 自动优选' : '✓ 使用中',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        isBeginner ? node.regionDisplayName : '${node.regionDisplayName} · ${node.server}:${node.serverPort}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: isBeginner ? null : 'monospace',
                          color: palette.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ProtocolPill(badge: node.protocolBadge),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              SignalLatencyBadge(latencyMs: node.latencyMs, palette: palette),
              if (!isBeginner) ...[
                const SizedBox(height: 4),
                PopupMenuButton<String>(
                  tooltip: '节点操作',
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  color: palette.surfaceSolid,
                  icon: Icon(Icons.more_horiz_rounded, size: 18, color: palette.textMuted),
                  onSelected: (action) {
                    if (action == 'edit') {
                      onEdit();
                    } else if (action == 'delete') {
                      onDelete();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 16, color: palette.textPrimary),
                          const SizedBox(width: 8),
                          Text('编辑节点', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 16, color: palette.danger),
                          const SizedBox(width: 8),
                          Text('删除节点', style: TextStyle(fontSize: 12, color: palette.danger)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
