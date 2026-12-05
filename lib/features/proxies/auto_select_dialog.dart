import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/state/app_controller.dart';

/// 配置参与「自动选择最低延迟线路」的候选线路池对话框
class AutoSelectLinesDialog extends ConsumerStatefulWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const AutoSelectLinesDialog({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  static Future<void> show(
    BuildContext context, {
    required SkinPalette palette,
    required void Function(String message) onShowToast,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => AutoSelectLinesDialog(
        palette: palette,
        onShowToast: onShowToast,
      ),
    );
  }

  @override
  ConsumerState<AutoSelectLinesDialog> createState() => _AutoSelectLinesDialogState();
}

class _AutoSelectLinesDialogState extends ConsumerState<AutoSelectLinesDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  late bool _useAll;
  late Set<String> _selectedIds;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final state = ref.read(appControllerProvider);
    _useAll = state.autoSelectAllLines;
    _selectedIds = state.autoSelectLineIds.toSet();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Set<String> _allExistingLineIds(ProxyAppState state) => {
        ...state.realNodes.map((n) => n.id),
        ...state.chains.map((c) => c.id),
      };

  void _toggleLine(String id, ProxyAppState state) {
    setState(() {
      if (_useAll) {
        _useAll = false;
        _selectedIds = _allExistingLineIds(state);
      }
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);

    final realNodes = appState.realNodes;
    final chains = appState.chains;
    final totalCount = realNodes.length + chains.length;
    final query = _searchCtrl.text.trim().toLowerCase();

    final filteredChains = query.isEmpty
        ? chains
        : chains.where((c) => c.name.toLowerCase().contains(query)).toList();

    final filteredNodes = query.isEmpty
        ? realNodes
        : realNodes.where((n) {
            return n.name.toLowerCase().contains(query) ||
                n.server.toLowerCase().contains(query) ||
                n.regionDisplayName.toLowerCase().contains(query) ||
                n.protocolBadge.toLowerCase().contains(query);
          }).toList();

    final effectiveSelectedCount = _useAll
        ? totalCount
        : _allExistingLineIds(appState).where(_selectedIds.contains).length;

    return Dialog(
      backgroundColor: palette.surfaceSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: palette.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: palette.brandGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.auto_fix_high_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '配置自动切换候选线路',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: palette.textPrimary,
                          ),
                        ),
                        Text(
                          '自由勾选参与最低延迟自动择优的节点与链式代理（默认全部线路）',
                          style: TextStyle(fontSize: 11, color: palette.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: palette.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.bgPrimary,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _useAll ? palette.accentPrimary.withValues(alpha: 0.5) : palette.borderSubtle,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '默认包含全部已存在线路',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: palette.textPrimary,
                            ),
                          ),
                          Text(
                            '开启后将自动涵盖现有及后续新导入的所有节点与链式代理',
                            style: TextStyle(fontSize: 11, color: palette.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: _useAll,
                      activeTrackColor: palette.accentPrimary,
                      onChanged: (v) {
                        setState(() {
                          _useAll = v;
                          if (!v && _selectedIds.isEmpty) {
                            _selectedIds = _allExistingLineIds(appState);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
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
                        hintText: '搜索线路名称、地址或地区...',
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
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _useAll = false;
                        _selectedIds.addAll([
                          ...filteredChains.map((c) => c.id),
                          ...filteredNodes.map((n) => n.id),
                        ]);
                      });
                    },
                    child: Text('全选当前', style: TextStyle(fontSize: 11, color: palette.accentPrimary)),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _useAll = false;
                        _selectedIds.clear();
                      });
                    },
                    child: Text('清空', style: TextStyle(fontSize: 11, color: palette.textMuted)),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _useAll = true;
                        _selectedIds.clear();
                      });
                    },
                    child: Text('恢复全部', style: TextStyle(fontSize: 11, color: palette.accentPrimary)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: totalCount == 0
                    ? Center(
                        child: Text(
                          '暂无真实可用线路，请先导入订阅或添加节点',
                          style: TextStyle(fontSize: 12, color: palette.textMuted),
                        ),
                      )
                    : ListView(
                        children: [
                          if (filteredChains.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6, top: 2),
                              child: Text(
                                '链式代理 (${filteredChains.length})',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: palette.accentPrimary,
                                ),
                              ),
                            ),
                            ...filteredChains.map((c) {
                              final checked = _useAll || _selectedIds.contains(c.id);
                              final delay = appState.chainLatency[c.id] ?? -1;
                              return _LineCheckRow(
                                palette: palette,
                                title: '⛓ ${c.name}',
                                subtitle: '链式出口代理',
                                checked: checked,
                                latencyMs: delay,
                                onTap: () => _toggleLine(c.id, appState),
                              );
                            }),
                            const SizedBox(height: 10),
                          ],
                          if (filteredNodes.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6, top: 2),
                              child: Text(
                                '节点线路 (${filteredNodes.length})',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textMuted,
                                ),
                              ),
                            ),
                            ...filteredNodes.map((n) {
                              final checked = _useAll || _selectedIds.contains(n.id);
                              return _LineCheckRow(
                                palette: palette,
                                regionCode: n.regionCode,
                                title: n.name,
                                subtitle: '${n.protocolBadge} · ${n.server}:${n.serverPort}',
                                checked: checked,
                                latencyMs: n.latencyMs,
                                onTap: () => _toggleLine(n.id, appState),
                              );
                            }),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _useAll
                        ? '已选：默认全部线路 ($totalCount / $totalCount 条)'
                        : '已自选：$effectiveSelectedCount / $totalCount 条线路',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.textPrimary),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        child: Text('取消', style: TextStyle(color: palette.textMuted)),
                      ),
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: palette.brandGradient,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ElevatedButton(
                          onPressed: _saving
                              ? null
                              : () async {
                                  if (!_useAll && effectiveSelectedCount == 0) {
                                    widget.onShowToast('请至少选择 1 条候选线路，或开启「默认全部线路」');
                                    return;
                                  }
                                  setState(() => _saving = true);
                                  final msg = await ctrl.updateAutoSelectPool(
                                    useAllLines: _useAll,
                                    selectedLineIds: _selectedIds.toList(),
                                  );
                                  if (context.mounted) {
                                    Navigator.of(context).pop();
                                  }
                                  widget.onShowToast(msg);
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          ),
                          child: Text(
                            _saving ? '保存中...' : '保存配置',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LineCheckRow extends StatelessWidget {
  final SkinPalette palette;
  final String? regionCode;
  final String title;
  final String subtitle;
  final bool checked;
  final int latencyMs;
  final VoidCallback onTap;

  const _LineCheckRow({
    required this.palette,
    this.regionCode,
    required this.title,
    required this.subtitle,
    required this.checked,
    required this.latencyMs,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: checked ? palette.accentPrimary.withValues(alpha: 0.08) : palette.bgPrimary,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: checked ? palette.accentPrimary.withValues(alpha: 0.45) : palette.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              Checkbox(
                value: checked,
                onChanged: (_) => onTap(),
                activeColor: palette.accentPrimary,
                visualDensity: VisualDensity.compact,
              ),
              if (regionCode != null) ...[
                RegionBadge(regionCode: regionCode!),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.textPrimary),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontFamily: 'monospace', color: palette.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SignalLatencyBadge(latencyMs: latencyMs, palette: palette),
            ],
          ),
        ),
      ),
    );
  }
}
