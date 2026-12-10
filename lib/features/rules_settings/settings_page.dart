import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';
import '../../core/updater/app_updater.dart';
import '../updater/update_dialog.dart';

class SettingsPage extends ConsumerWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const SettingsPage({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    final isBeginner = appState.userExperienceMode == UserExperienceMode.beginner;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  isBeginner ? '基础设置与软件更新' : '安全防泄漏与四端系统级配置',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isBeginner
                      ? '开机自启、后台悬浮网速条与版本更新（简洁易懂，开箱即用）'
                      : '内置 Fake-IP DNS 引擎、Android 分应用绕过、iOS 50MB 低内存模式与桌面断网自愈守护',
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
            if (!isBeginner)
              OutlinedButton.icon(
                onPressed: () => _showCompiledConfigDialog(context, ctrl.previewCompiledSingBoxJson()),
                icon: Icon(Icons.code_rounded, size: 16, color: palette.accentPrimary),
                label: Text(
                  '预览生成的 sing-box JSON',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.accentPrimary),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: palette.borderStrong),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        GlassCard(
          palette: palette,
          padding: const EdgeInsets.all(16),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '使用模式偏好（重启后自动记忆）',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    appState.userExperienceMode.subtitle,
                    style: TextStyle(fontSize: 12, color: palette.textMuted),
                  ),
                ],
              ),
              SegmentedButton<UserExperienceMode>(
                segments: UserExperienceMode.values
                    .map(
                      (m) => ButtonSegment<UserExperienceMode>(
                        value: m,
                        icon: Icon(
                          m == UserExperienceMode.beginner
                              ? Icons.auto_awesome_rounded
                              : Icons.tune_rounded,
                          size: 16,
                        ),
                        label: Text(
                          m == UserExperienceMode.beginner ? '小白极简' : '大佬专业',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    )
                    .toList(),
                selected: {appState.userExperienceMode},
                onSelectionChanged: (sel) {
                  if (sel.isEmpty) return;
                  final next = sel.first;
                  ctrl.setUserExperienceMode(next);
                  onShowToast('已切换至${next.label}');
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassCard(
          palette: palette,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(18),
                child: Wrap(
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
                              '应用版本与自动更新 · v${AppVersionInfo.currentVersion}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                            if (appState.availableUpdate?.hasUpdate == true) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  gradient: palette.brandGradient,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '发现新版 v${appState.availableUpdate!.manifest?.version ?? ''}',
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
                        const SizedBox(height: 4),
                        Text(
                          '公开更新源：${AppVersionInfo.defaultReleaseRepo}（支持安装包校验与一键升级）',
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
                        onPressed: appState.checkingUpdate
                            ? null
                            : () async {
                                final existing = appState.availableUpdate;
                                if (existing != null && existing.hasUpdate) {
                                  if (context.mounted) {
                                    await UpdateDialog.show(
                                      context,
                                      palette: palette,
                                      checkResult: existing,
                                      onShowToast: onShowToast,
                                    );
                                  }
                                  return;
                                }
                                final res = await ctrl.checkForUpdates();
                                if (!context.mounted) return;
                                if (res.hasUpdate && res.manifest != null) {
                                  await UpdateDialog.show(
                                    context,
                                    palette: palette,
                                    checkResult: res,
                                    onShowToast: onShowToast,
                                  );
                                } else if (res.error != null) {
                                  onShowToast('检查更新失败：${res.error}');
                                } else {
                                  onShowToast('当前已是最新版本 (v${res.currentVersion})');
                                }
                              },
                        icon: appState.checkingUpdate
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : Icon(
                                appState.availableUpdate?.hasUpdate == true
                                    ? Icons.system_update_rounded
                                    : Icons.refresh_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                        label: Text(
                          appState.checkingUpdate
                              ? '检查中...'
                              : (appState.availableUpdate?.hasUpdate == true ? '查看新版本' : '检查更新'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          disabledBackgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: palette.borderSubtle),
              _SettingSwitchRow(
                palette: palette,
                title: '启动时自动检查更新',
                subtitle: '应用启动后静默检索是否有新版本，发现更新时自动弹出更新提示',
                value: appState.autoCheckUpdate,
                onChanged: (v) {
                  ctrl.updateAutoCheckUpdate(v);
                  onShowToast(v ? '已开启启动时自动检查更新' : '已关闭启动时自动检查更新');
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassCard(
          palette: palette,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _SettingSwitchRow(
                palette: palette,
                title: '开机自动启动 (Windows / macOS)',
                subtitle: '系统登录桌面时自动静默启动「你追我呀 Proxy」，无需每次手动打开客户端',
                value: appState.launchAtStartup,
                onChanged: (v) async {
                  final msg = await ctrl.updateLaunchAtStartup(v);
                  onShowToast(msg);
                },
              ),
              Divider(height: 1, color: palette.borderSubtle),
              _SettingSwitchRow(
                palette: palette,
                title: '后台实时上下行速率显示 (Windows / macOS)',
                subtitle: 'Windows 最小化到后台时显示可拖拽悬浮网速条与托盘提示，macOS 在顶部菜单栏实时展示上下行网速',
                value: appState.showTraySpeed,
                onChanged: (v) {
                  ctrl.updateShowTraySpeed(v);
                  onShowToast(v ? '已开启后台实时速率显示' : '已关闭后台实时速率显示');
                },
              ),
              if (!isBeginner) ...[
                Divider(height: 1, color: palette.borderSubtle),
                _SettingSwitchRow(
                  palette: palette,
                  title: 'Fake-IP 极速防污染 DNS 引擎 (强烈推荐)',
                  subtitle: '国内与测速域名走 UDP 223.5.5.5 直连解析，海外域名走无污染远端解析（已内置 speedtest.cn 跳过白名单）',
                  value: appState.fakeIpEnabled,
                  onChanged: (v) {
                    ctrl.updateFakeIp(v);
                    onShowToast('Fake-IP DNS 策略已更新');
                  },
                ),
                Divider(height: 1, color: palette.borderSubtle),
                _SettingSwitchRow(
                  palette: palette,
                  title: '仅 IPv4 出口防风控 (禁用脏 IPv6 · 推荐)',
                  subtitle: '强制仅解析 IPv4 并关闭桌面 TUN IPv6 路由，避开机场滥用的 IPv6 出口段，减少 Google 人机验证',
                  value: appState.preferIpv4Only,
                  onChanged: (v) async {
                    final msg = await ctrl.updatePreferIpv4Only(v);
                    onShowToast(msg);
                  },
                ),
                Divider(height: 1, color: palette.borderSubtle),
                _SettingSwitchRow(
                  palette: palette,
                  title: '广告与跟踪域名拦截 (geosite-ads · 默认关闭)',
                  subtitle: '拦截广告与统计回调域名；默认关闭以避免误杀 speedtest.cn 及 Gemini / Google 服务部分资源',
                  value: appState.blockAdsEnabled,
                  onChanged: (v) async {
                    final msg = await ctrl.updateBlockAds(v);
                    onShowToast(msg);
                  },
                ),
                Divider(height: 1, color: palette.borderSubtle),
                _SettingSwitchRow(
                  palette: palette,
                  title: '异常退出断网自愈保护 (Windows Service / macOS Helper)',
                  subtitle: '当进程被强杀或系统关机时自动复位 WinINET 系统代理与路由表，杜绝关软件后浏览器无法上网',
                  value: appState.autoKillSwitchProtection,
                  onChanged: (v) {
                    ctrl.updateAutoKillSwitch(v);
                    onShowToast('异常断网自愈守护设置已保存');
                  },
                ),
                Divider(height: 1, color: palette.borderSubtle),
                _SettingSwitchRow(
                  palette: palette,
                  title: '局域网设备代理共享 (Allow LAN · 0.0.0.0:${appState.mixedPort})',
                  subtitle: '允许同一 Wi-Fi 下的 PS5 / Switch / Apple TV / 手机直接共享本机加速通道',
                  value: appState.allowLan,
                  onChanged: (v) {
                    ctrl.updateAllowLan(v);
                    onShowToast(v ? '已开启局域网共享 0.0.0.0:${appState.mixedPort}' : '已关闭局域网共享');
                  },
                ),
                Divider(height: 1, color: palette.borderSubtle),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '分应用代理分流 (Android VpnService & 桌面进程规则)',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '自动绕过微信、支付宝、钉钉、手机银行等国内应用，避免异地登录风控并节省高速订阅流量',
                              style: TextStyle(fontSize: 12, color: palette.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: palette.bgPrimary,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: palette.borderSubtle),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<PerAppProxyMode>(
                            value: appState.perAppProxyMode,
                            dropdownColor: palette.surfaceSolid,
                            items: PerAppProxyMode.values.map((m) {
                              return DropdownMenuItem(
                                value: m,
                                child: Text(m.label, style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                              );
                            }).toList(),
                            onChanged: (m) {
                              if (m != null) {
                                ctrl.updatePerAppProxyMode(m);
                                onShowToast('分应用代理策略已切换：${m.label}');
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (isBeginner)
          GlassCard(
            palette: palette,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 18, color: palette.accentPrimary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '当前为小白极简模式，已自动隐藏 DNS、局域网共享、自定义分流规则等专业参数。',
                    style: TextStyle(fontSize: 12, color: palette.textMuted),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    ctrl.setUserExperienceMode(UserExperienceMode.expert);
                    onShowToast('已切换至大佬专业模式');
                  },
                  child: Text(
                    '切到大佬模式',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.accentPrimary),
                  ),
                ),
              ],
            ),
          )
        else
          GlassCard(
            palette: palette,
            padding: const EdgeInsets.all(18),
            child: Column(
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
                          '自定义分流规则 (${appState.customRules.length})',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '优先级高于默认分流，可手动指定任意域名或 IP 段强制走代理、直连或拦截',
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
                        onPressed: () => _showAddCustomRuleDialog(context, ctrl, appState),
                        icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
                        label: const Text(
                          '新增规则',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (appState.customRules.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
                    decoration: BoxDecoration(
                      color: palette.bgPrimary,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.borderSubtle),
                    ),
                    child: Text(
                      '暂无自定义规则。示例：可添加 domain_suffix「gemini.com -> 走代理」或「speedtest.cn -> 直连」。',
                      style: TextStyle(fontSize: 12, color: palette.textMuted),
                    ),
                  )
                else
                  ...appState.customRules.map((rule) {
                    String? resolvedTargetName = rule.targetOutboundName;
                    if (rule.action == 'proxy' && rule.targetOutboundId != null && rule.targetOutboundId!.isNotEmpty) {
                      final matchedChain = appState.chains.where((c) => c.id == rule.targetOutboundId).firstOrNull;
                      if (matchedChain != null) {
                        resolvedTargetName = '⛓ ${matchedChain.name}';
                      } else {
                        final matchedNode = appState.realNodes.where((n) => n.id == rule.targetOutboundId).firstOrNull;
                        if (matchedNode != null) {
                          resolvedTargetName = matchedNode.name;
                        }
                      }
                    }
                    final proxyLabel = (resolvedTargetName != null && resolvedTargetName.isNotEmpty)
                        ? '走 $resolvedTargetName'
                        : '走代理';
                    final (label, color) = switch (rule.action) {
                      'direct' => ('直连', palette.success),
                      'block' => ('拦截', palette.danger),
                      _ => (proxyLabel, palette.accentPrimary),
                    };
                    final matchLabel = switch (rule.matchType) {
                      'domain_keyword' => '域名关键字',
                      'ip_cidr' => 'IP 网段',
                      _ => '域名后缀',
                    };
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: palette.bgPrimary,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: palette.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: color.withValues(alpha: 0.35)),
                              ),
                              child: Text(
                                label,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              matchLabel,
                              style: TextStyle(fontSize: 11, color: palette.textMuted),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                rule.pattern,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'monospace',
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '删除规则',
                              visualDensity: VisualDensity.compact,
                              onPressed: () async {
                                final msg = await ctrl.deleteCustomRule(rule.id);
                                onShowToast(msg);
                              },
                              icon: Icon(Icons.delete_outline_rounded, size: 17, color: palette.danger),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
      ],
    );
  }

  void _showAddCustomRuleDialog(BuildContext context, AppController ctrl, ProxyAppState appState) {
    String matchType = 'domain_suffix';
    String action = 'proxy';
    String? targetOutboundId;
    final patternCtrl = TextEditingController();
    final Map<String, String> outboundNameMap = {
      for (final c in appState.chains) c.id: '⛓ ${c.name}',
      for (final n in appState.realNodes) n.id: n.name,
    };

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: palette.surfaceSolid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: palette.borderStrong),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '新增自定义分流规则',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: palette.textPrimary),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: matchType,
                    dropdownColor: palette.surfaceSolid,
                    decoration: InputDecoration(
                      labelText: '匹配类型',
                      labelStyle: TextStyle(fontSize: 12, color: palette.textMuted),
                      filled: true,
                      fillColor: palette.bgPrimary,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'domain_suffix',
                        child: Text('域名后缀 (domain_suffix)', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                      ),
                      DropdownMenuItem(
                        value: 'domain_keyword',
                        child: Text('域名关键字 (domain_keyword)', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                      ),
                      DropdownMenuItem(
                        value: 'ip_cidr',
                        child: Text('IP 网段 (ip_cidr)', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setLocal(() => matchType = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: patternCtrl,
                    maxLines: 2,
                    minLines: 1,
                    style: TextStyle(fontSize: 12, color: palette.textPrimary),
                    decoration: InputDecoration(
                      labelText: '匹配内容（支持逗号分隔批量填入）',
                      hintText: '例如 gemini.com 或 google.com, openai.com',
                      hintStyle: TextStyle(fontSize: 11, color: palette.textMuted),
                      labelStyle: TextStyle(fontSize: 12, color: palette.textMuted),
                      filled: true,
                      fillColor: palette.bgPrimary,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      avatar: Icon(Icons.auto_awesome_rounded, size: 14, color: palette.accentPrimary),
                      label: Text(
                        '一键填入 Google / AI 域名',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.accentPrimary),
                      ),
                      backgroundColor: palette.accentPrimary.withValues(alpha: 0.1),
                      side: BorderSide(color: palette.accentPrimary.withValues(alpha: 0.3)),
                      onPressed: () {
                        setLocal(() {
                          matchType = 'domain_suffix';
                          action = 'proxy';
                          patternCtrl.text = 'google.com, googleapis.com, gemini.google.com, openai.com, chatgpt.com';
                        });
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: action,
                    dropdownColor: palette.surfaceSolid,
                    decoration: InputDecoration(
                      labelText: '执行动作',
                      labelStyle: TextStyle(fontSize: 12, color: palette.textMuted),
                      filled: true,
                      fillColor: palette.bgPrimary,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'proxy',
                        child: Text('走代理 (PROXY)', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                      ),
                      DropdownMenuItem(
                        value: 'direct',
                        child: Text('直连 (DIRECT)', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                      ),
                      DropdownMenuItem(
                        value: 'block',
                        child: Text('拦截 (REJECT)', style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setLocal(() {
                          action = v;
                          if (action != 'proxy') {
                            targetOutboundId = null;
                          }
                        });
                      }
                    },
                  ),
                  if (action == 'proxy') ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: targetOutboundId,
                      isExpanded: true,
                      dropdownColor: palette.surfaceSolid,
                      decoration: InputDecoration(
                        labelText: '指定出口线路（仅走代理时可选）',
                        labelStyle: TextStyle(fontSize: 12, color: palette.textMuted),
                        filled: true,
                        fillColor: palette.bgPrimary,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            '默认当前主代理 (PROXY)',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: palette.textPrimary),
                          ),
                        ),
                        ...appState.chains.map(
                          (c) => DropdownMenuItem<String?>(
                            value: c.id,
                            child: Text(
                              '⛓ ${c.name}（链式落地）',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: palette.accentPrimary, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                        ...appState.realNodes.map(
                          (n) => DropdownMenuItem<String?>(
                            value: n.id,
                            child: Text(
                              n.name,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: palette.textPrimary),
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        setLocal(() => targetOutboundId = v);
                      },
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text('取消', style: TextStyle(color: palette.textMuted)),
                      ),
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: palette.brandGradient,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ElevatedButton(
                          onPressed: () async {
                            final pat = patternCtrl.text.trim();
                            if (pat.isEmpty) {
                              onShowToast('请输入要匹配的域名或 IP 段');
                              return;
                            }
                            Navigator.of(ctx).pop();
                            final msg = await ctrl.addCustomRule(
                              matchType: matchType,
                              pattern: pat,
                              action: action,
                              targetOutboundId: action == 'proxy' ? targetOutboundId : null,
                              targetOutboundName:
                                  (action == 'proxy' && targetOutboundId != null)
                                      ? outboundNameMap[targetOutboundId]
                                      : null,
                            );
                            onShowToast(msg);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          ),
                          child: const Text(
                            '保存规则',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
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
    ).whenComplete(patternCtrl.dispose);
  }

  void _showCompiledConfigDialog(BuildContext context, String jsonText) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: palette.surfaceSolid,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 560),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '实时生成的 sing-box 核心配置 (JSON)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: palette.textPrimary,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: jsonText));
                        onShowToast('已复制完整 sing-box 配置到剪贴板');
                      },
                      icon: Icon(Icons.copy_rounded, size: 15, color: palette.accentPrimary),
                      label: Text('复制 JSON', style: TextStyle(color: palette.accentPrimary)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.bgPrimary,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.borderSubtle),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        jsonText,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingSwitchRow extends StatelessWidget {
  final SkinPalette palette;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingSwitchRow({
    required this.palette,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(
            value: value,
            activeTrackColor: palette.accentPrimary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
