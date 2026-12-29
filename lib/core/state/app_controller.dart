import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../clash_api/clash_api_client.dart';
import '../config_compiler/singbox_config_compiler.dart';
import '../engine/core_engine_bridge.dart';
import '../models/proxy_models.dart';
import '../parser/unified_profile_parser.dart';
import '../storage/app_file_helper.dart';
import '../updater/app_updater.dart';

/// 全局应用不可变状态快照
class ProxyAppState {
  final AppSkin skin;
  final ProductEdition edition;
  final UserExperienceMode userExperienceMode;
  final bool connected;
  final bool connecting;
  final bool runningRealCore;
  final int uptimeSeconds;
  final InboundMode inboundMode;
  final RoutingMode routingMode;
  final PerAppProxyMode perAppProxyMode;
  final bool fakeIpEnabled;
  final bool preferIpv4Only;
  final bool blockAdsEnabled;
  final bool autoKillSwitchProtection;
  final bool allowLan;
  final bool launchAtStartup;
  final bool showTraySpeed;
  final int mixedPort;
  final String selectedGroup;
  final String? selectedNodeId;
  final bool testingLatency;
  final bool sortByLatency;
  final int liveLatencyMs;
  final bool liveLatencyProbing;
  final bool liveLatencyTcpOnly;
  final List<int> liveLatencyHistory;
  final String? exitIpInfo;

  final double downSpeedKB;
  final double upSpeedKB;
  final int sessionDownBytes;
  final int sessionUpBytes;
  final List<double> downHistory;
  final List<double> upHistory;

  final List<ProxyNode> nodes;
  final List<SubscriptionProfile> profiles;
  final List<ActiveConnectionItem> connections;
  final List<CustomRoutingRule> customRules;
  final List<ProxyChain> chains;
  final Map<String, int> chainLatency;
  final String? statusBannerMessage;
  final bool autoCheckUpdate;
  final String skippedUpdateVersion;
  final bool checkingUpdate;
  final UpdateCheckResult? availableUpdate;
  final bool autoSelectLowestLatency;
  final bool autoSelectAllLines;
  final List<String> autoSelectLineIds;
  final String? autoSelectedOutboundTag;

  const ProxyAppState({
    this.skin = AppSkin.aurora,
    this.edition = ProductEdition.v1Standalone,
    this.userExperienceMode = UserExperienceMode.beginner,
    this.connected = false,
    this.connecting = false,
    this.runningRealCore = false,
    this.uptimeSeconds = 0,
    // 桌面端默认开启免管理员开箱即用的系统代理模式，移动端为系统 VPN (TUN)
    this.inboundMode = InboundMode.systemProxy,
    this.routingMode = RoutingMode.rule,
    this.perAppProxyMode = PerAppProxyMode.bypassCn,
    this.fakeIpEnabled = true,
    this.preferIpv4Only = true,
    this.blockAdsEnabled = false,
    this.autoKillSwitchProtection = true,
    this.allowLan = false,
    this.launchAtStartup = false,
    this.showTraySpeed = true,
    this.mixedPort = 7890,
    this.selectedGroup = 'auto',
    this.selectedNodeId,
    this.testingLatency = false,
    this.sortByLatency = false,
    this.liveLatencyMs = -1,
    this.liveLatencyProbing = false,
    this.liveLatencyTcpOnly = false,
    this.liveLatencyHistory = const [],
    this.exitIpInfo,
    this.downSpeedKB = 0,
    this.upSpeedKB = 0,
    this.sessionDownBytes = 0,
    this.sessionUpBytes = 0,
    this.downHistory = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.upHistory = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.nodes = const [],
    this.profiles = const [],
    this.connections = const [],
    this.customRules = const [],
    this.chains = const [],
    this.chainLatency = const {},
    this.statusBannerMessage,
    this.autoCheckUpdate = true,
    this.skippedUpdateVersion = '',
    this.checkingUpdate = false,
    this.availableUpdate,
    this.autoSelectLowestLatency = false,
    this.autoSelectAllLines = true,
    this.autoSelectLineIds = const [],
    this.autoSelectedOutboundTag,
  });

  List<ProxyNode> get realNodes => nodes.where((n) => !n.server.endsWith('.example.com')).toList();

  int get totalAvailableLinesCount => realNodes.length + chains.length;

  int get activeAutoSelectPoolCount {
    if (autoSelectAllLines) return totalAvailableLinesCount;
    final validNodeIds = realNodes.map((n) => n.id).toSet();
    final validChainIds = chains.map((c) => c.id).toSet();
    final count = autoSelectLineIds.where((id) => validNodeIds.contains(id) || validChainIds.contains(id)).toSet().length;
    return count > 0 ? count : totalAvailableLinesCount;
  }

  ProxyNode? get lowestLatencyCandidateNode {
    final reals = realNodes;
    if (reals.isEmpty && chains.isEmpty) return null;
    final selectedSet = autoSelectLineIds.toSet();
    final useAll = autoSelectAllLines || selectedSet.isEmpty;

    ProxyNode? bestNode;
    int bestMs = 999999;

    for (final n in reals) {
      if (!useAll && !selectedSet.contains(n.id)) continue;
      if (n.latencyMs > 0 && n.latencyMs < bestMs) {
        bestMs = n.latencyMs;
        bestNode = n;
      }
    }
    for (final c in chains) {
      if (!useAll && !selectedSet.contains(c.id)) continue;
      final ms = chainLatency[c.id] ?? -1;
      final landing = ProxyChain.resolveNode(reals, c.landingNodeId, c.landingKey);
      if (landing != null && ms > 0 && ms < bestMs) {
        bestMs = ms;
        bestNode = landing.copyWith(name: '⛓ ${c.name}', latencyMs: ms);
      }
    }
    if (bestNode != null) return bestNode;
    if (reals.isNotEmpty) {
      if (useAll) return reals.first;
      return reals.where((n) => selectedSet.contains(n.id)).firstOrNull ?? reals.first;
    }
    return null;
  }

  ProxyChain? get activeChain => chains.where((c) => c.id == selectedNodeId).firstOrNull;

  ProxyNode? get activeNode {
    if (nodes.isEmpty) return null;
    final ch = activeChain;
    if (ch != null) {
      final landing = ProxyChain.resolveNode(nodes, ch.landingNodeId, ch.landingKey);
      if (landing != null) return landing.copyWith(name: '⛓ ${ch.name}');
    }
    return nodes.firstWhere(
      (n) => n.id == selectedNodeId,
      orElse: () => nodes.first,
    );
  }

  double get sessionTotalGB => (sessionDownBytes + sessionUpBytes) / (1024 * 1024 * 1024);

  ProxyAppState copyWith({
    AppSkin? skin,
    ProductEdition? edition,
    UserExperienceMode? userExperienceMode,
    bool? connected,
    bool? connecting,
    bool? runningRealCore,
    int? uptimeSeconds,
    InboundMode? inboundMode,
    RoutingMode? routingMode,
    PerAppProxyMode? perAppProxyMode,
    bool? fakeIpEnabled,
    bool? preferIpv4Only,
    bool? blockAdsEnabled,
    bool? autoKillSwitchProtection,
    bool? allowLan,
    bool? launchAtStartup,
    bool? showTraySpeed,
    int? mixedPort,
    String? selectedGroup,
    String? selectedNodeId,
    bool? testingLatency,
    bool? sortByLatency,
    int? liveLatencyMs,
    bool? liveLatencyProbing,
    bool? liveLatencyTcpOnly,
    List<int>? liveLatencyHistory,
    String? exitIpInfo,
    double? downSpeedKB,
    double? upSpeedKB,
    int? sessionDownBytes,
    int? sessionUpBytes,
    List<double>? downHistory,
    List<double>? upHistory,
    List<ProxyNode>? nodes,
    List<SubscriptionProfile>? profiles,
    List<ActiveConnectionItem>? connections,
    List<CustomRoutingRule>? customRules,
    List<ProxyChain>? chains,
    Map<String, int>? chainLatency,
    String? statusBannerMessage,
    bool? autoCheckUpdate,
    String? skippedUpdateVersion,
    bool? checkingUpdate,
    UpdateCheckResult? availableUpdate,
    bool clearAvailableUpdate = false,
    bool? autoSelectLowestLatency,
    bool? autoSelectAllLines,
    List<String>? autoSelectLineIds,
    String? autoSelectedOutboundTag,
    bool clearAutoSelectedTag = false,
  }) {
    return ProxyAppState(
      skin: skin ?? this.skin,
      edition: edition ?? this.edition,
      userExperienceMode: userExperienceMode ?? this.userExperienceMode,
      connected: connected ?? this.connected,
      connecting: connecting ?? this.connecting,
      runningRealCore: runningRealCore ?? this.runningRealCore,
      uptimeSeconds: uptimeSeconds ?? this.uptimeSeconds,
      inboundMode: inboundMode ?? this.inboundMode,
      routingMode: routingMode ?? this.routingMode,
      perAppProxyMode: perAppProxyMode ?? this.perAppProxyMode,
      fakeIpEnabled: fakeIpEnabled ?? this.fakeIpEnabled,
      preferIpv4Only: preferIpv4Only ?? this.preferIpv4Only,
      blockAdsEnabled: blockAdsEnabled ?? this.blockAdsEnabled,
      autoKillSwitchProtection: autoKillSwitchProtection ?? this.autoKillSwitchProtection,
      allowLan: allowLan ?? this.allowLan,
      launchAtStartup: launchAtStartup ?? this.launchAtStartup,
      showTraySpeed: showTraySpeed ?? this.showTraySpeed,
      mixedPort: mixedPort ?? this.mixedPort,
      selectedGroup: selectedGroup ?? this.selectedGroup,
      selectedNodeId: selectedNodeId ?? this.selectedNodeId,
      testingLatency: testingLatency ?? this.testingLatency,
      sortByLatency: sortByLatency ?? this.sortByLatency,
      liveLatencyMs: liveLatencyMs ?? this.liveLatencyMs,
      liveLatencyProbing: liveLatencyProbing ?? this.liveLatencyProbing,
      liveLatencyTcpOnly: liveLatencyTcpOnly ?? this.liveLatencyTcpOnly,
      liveLatencyHistory: liveLatencyHistory ?? this.liveLatencyHistory,
      exitIpInfo: exitIpInfo ?? this.exitIpInfo,
      downSpeedKB: downSpeedKB ?? this.downSpeedKB,
      upSpeedKB: upSpeedKB ?? this.upSpeedKB,
      sessionDownBytes: sessionDownBytes ?? this.sessionDownBytes,
      sessionUpBytes: sessionUpBytes ?? this.sessionUpBytes,
      downHistory: downHistory ?? this.downHistory,
      upHistory: upHistory ?? this.upHistory,
      nodes: nodes ?? this.nodes,
      profiles: profiles ?? this.profiles,
      connections: connections ?? this.connections,
      customRules: customRules ?? this.customRules,
      chains: chains ?? this.chains,
      chainLatency: chainLatency ?? this.chainLatency,
      statusBannerMessage: statusBannerMessage,
      autoCheckUpdate: autoCheckUpdate ?? this.autoCheckUpdate,
      skippedUpdateVersion: skippedUpdateVersion ?? this.skippedUpdateVersion,
      checkingUpdate: checkingUpdate ?? this.checkingUpdate,
      availableUpdate: clearAvailableUpdate ? null : (availableUpdate ?? this.availableUpdate),
      autoSelectLowestLatency: autoSelectLowestLatency ?? this.autoSelectLowestLatency,
      autoSelectAllLines: autoSelectAllLines ?? this.autoSelectAllLines,
      autoSelectLineIds: autoSelectLineIds ?? this.autoSelectLineIds,
      autoSelectedOutboundTag:
          clearAutoSelectedTag ? null : (autoSelectedOutboundTag ?? this.autoSelectedOutboundTag),
    );
  }
}

final appControllerProvider = NotifierProvider<AppController, ProxyAppState>(AppController.new);

class AppController extends Notifier<ProxyAppState> {
  static const MethodChannel _windowChannel = MethodChannel('com.catchme.proxy/window');
  final CoreEngineBridge _engine = CoreEngineBridge();
  ClashApiClient _clashApi = const ClashApiClient();
  final Random _rng = Random();

  Timer? _telemetryTimer;
  StreamSubscription<({int upBytesPerSec, int downBytesPerSec})>? _wsTrafficSub;
  String _compiledAutoPoolSignature = '';
  bool _refreshingLiveLatency = false;
  bool _fetchingConnections = false;
  int _consecutiveLiveLatencyFailures = 0;
  int _lastTraySpeedPushMs = 0;
  DateTime? _lastWakeRecoveryAt;
  bool _recoveringFromWake = false;

  void _pushDesktopTrayState({bool force = false}) {
    if (!Platform.isMacOS && !Platform.isWindows) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!force && nowMs - _lastTraySpeedPushMs < 800) return;
    _lastTraySpeedPushMs = nowMs;
    unawaited(
      _windowChannel
          .invokeMethod('updateTraySpeed', {
            'connected': state.connected,
            'showSpeed': state.showTraySpeed,
            'downKB': state.connected ? state.downSpeedKB : 0.0,
            'upKB': state.connected ? state.upSpeedKB : 0.0,
            'routingMode': state.routingMode.name,
            'inboundMode': state.inboundMode.name,
          })
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  String _computeAutoPoolSignature() {
    if (state.autoSelectAllLines) {
      final allIds = [
        ...state.realNodes.map((n) => n.id),
        ...state.chains.map((c) => c.id),
      ];
      return 'ALL:${allIds.join(',')}';
    }
    final validIds = state.autoSelectLineIds.toList()..sort();
    return 'CUSTOM:${validIds.join(',')}';
  }

  @override
  ProxyAppState build() {
    ref.onDispose(() {
      _telemetryTimer?.cancel();
      _wsTrafficSub?.cancel();
      _engine.stop();
    });
    Future.microtask(_loadPersistedOrSeedState);
    return _buildInitialSeedState();
  }

  ProxyAppState _buildInitialSeedState() {
    final isMobile = Platform.isAndroid || Platform.isIOS;
    const demoNodes = [
      ProxyNode(
        id: 'demo-hk-01',
        name: '示例节点 · 请点击左下角导入您的真实订阅',
        regionCode: 'HK',
        protocol: ProxyProtocol.vless,
        protocolBadge: 'VLESS · Reality',
        server: 'hk-demo.example.com',
        serverPort: 443,
        uuid: '9f4c8a10-6b2e-4f1a-9d31-cc82e7a109b4',
        tlsEnabled: true,
        sni: 'www.apple.com',
        utlsFingerprint: 'chrome',
        flow: 'xtls-rprx-vision',
        realityEnabled: true,
        realityPublicKey: 'bmXOC-F1FxEMF9dyiK2H5_1SUtzH0JuVo51h2wPfgyo',
        realityShortId: '6ba8',
        latencyMs: -1,
        profileId: 'demo-profile',
      ),
    ];

    final demoProfiles = [
      SubscriptionProfile(
        id: 'demo-profile',
        name: '初始示例配置（导入订阅后自动替换）',
        sourceFormat: '示例引导',
        totalBytes: 500 * 1024 * 1024 * 1024,
        expireAt: DateTime.now().add(const Duration(days: 30)),
        updatedAt: DateTime.now(),
        active: true,
      ),
    ];

    return ProxyAppState(
      inboundMode: isMobile ? InboundMode.tun : InboundMode.systemProxy,
      selectedNodeId: demoNodes.first.id,
      nodes: demoNodes,
      profiles: demoProfiles,
      connections: const [],
    );
  }

  /// 解析初始界面体验模式：优先恢复上次选择；旧版本升级无此字段时，若已配置过高级特性则自动保持大佬模式以兼容老用户习惯
  static UserExperienceMode resolveInitialExperienceMode({
    String? savedModeName,
    required bool hasLegacyAdvancedConfig,
  }) {
    if (savedModeName != null && savedModeName.isNotEmpty) {
      final matched = UserExperienceMode.values.where((m) => m.name == savedModeName).firstOrNull;
      if (matched != null) return matched;
    }
    return hasLegacyAdvancedConfig ? UserExperienceMode.expert : UserExperienceMode.beginner;
  }

  /// 根据上次保存的节点/链式 ID 或节点指纹，恢复重启前选中的线路（兼容订阅刷新后 ID 变化）
  static String? resolveRestoredSelectedId({
    required List<ProxyNode> nodes,
    required List<ProxyChain> chains,
    String? savedNodeId,
    String? savedNodeKey,
  }) {
    if (savedNodeId != null && savedNodeId.isNotEmpty) {
      if (chains.any((c) => c.id == savedNodeId)) return savedNodeId;
      if (nodes.any((n) => n.id == savedNodeId)) return savedNodeId;
    }
    if (savedNodeKey != null && savedNodeKey.isNotEmpty) {
      final matched = ProxyChain.resolveNode(nodes, savedNodeId ?? '', savedNodeKey);
      if (matched != null) return matched.id;
    }
    return nodes.firstOrNull?.id;
  }

  Future<void> _loadPersistedOrSeedState() async {
    try {
      if (Platform.isAndroid) {
        await CoreEngineBridge.prepareAndroidAssets();
      }
      final startupEnabled = await AppFileHelper.isLaunchAtStartupEnabled();
      state = state.copyWith(launchAtStartup: startupEnabled);

      final map = await AppFileHelper.readPersistedState();
      if (map == null) return;
      final skinStr = map['skin'] as String?;
      final editionStr = map['edition'] as String?;
      final experienceStr = map['user_experience_mode'] as String?;
      final routingStr = map['routing_mode'] as String?;
      final inboundStr = map['inbound_mode'] as String?;
      final perAppStr = map['per_app_proxy_mode'] as String?;
      final autoCheckUpdate = map['auto_check_update'] is bool ? map['auto_check_update'] as bool : true;
      final skippedUpdateVersion = (map['skipped_update_version'] ?? '').toString();
      final autoLowest =
          map['auto_select_lowest_latency'] is bool ? map['auto_select_lowest_latency'] as bool : false;
      final autoAll = map['auto_select_all_lines'] is bool ? map['auto_select_all_lines'] as bool : true;
      final autoLineIds = (map['auto_select_line_ids'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();

      final savedGroup = map['selected_group'] as String?;
      final savedNodeId = map['selected_node_id'] as String?;
      final savedNodeKey = map['selected_node_key'] as String?;
      final fakeIp = map['fake_ip_enabled'] is bool ? map['fake_ip_enabled'] as bool : state.fakeIpEnabled;
      final preferIpv4Only = map['prefer_ipv4_only'] is bool ? map['prefer_ipv4_only'] as bool : true;
      final blockAds = map['block_ads_enabled'] is bool ? map['block_ads_enabled'] as bool : false;
      final savedCustomRulesRaw = map['custom_rules'] as List<dynamic>?;
      final loadedCustomRules = (savedCustomRulesRaw != null)
          ? savedCustomRulesRaw.map((e) => CustomRoutingRule.fromJson(e as Map<String, dynamic>)).toList()
          : const <CustomRoutingRule>[];
      final killSwitch =
          map['auto_kill_switch'] is bool ? map['auto_kill_switch'] as bool : state.autoKillSwitchProtection;
      final allowLan = map['allow_lan'] is bool ? map['allow_lan'] as bool : state.allowLan;
      final showTraySpeed = map['show_tray_speed'] is bool ? map['show_tray_speed'] as bool : true;
      final sortByLatency = map['sort_by_latency'] is bool ? map['sort_by_latency'] as bool : state.sortByLatency;

      final routingMode = routingStr != null
          ? RoutingMode.values.where((r) => r.name == routingStr).firstOrNull
          : null;
      InboundMode? inboundMode = inboundStr != null
          ? InboundMode.values.where((m) => m.name == inboundStr).firstOrNull
          : null;
      if (Platform.isAndroid || Platform.isIOS) {
        inboundMode = InboundMode.tun;
      }
      final perAppMode = perAppStr != null
          ? PerAppProxyMode.values.where((m) => m.name == perAppStr).firstOrNull
          : null;
      final edition = editionStr != null
          ? ProductEdition.values.where((e) => e.name == editionStr).firstOrNull
          : null;

      final savedNodesRaw = map['saved_nodes'] as List<dynamic>?;
      final savedProfilesRaw = map['saved_profiles'] as List<dynamic>?;
      final savedChainsRaw = map['saved_chains'] as List<dynamic>?;
      final List<ProxyChain> loadedChains = (savedChainsRaw != null && savedChainsRaw.isNotEmpty)
          ? savedChainsRaw.map((e) => ProxyChain.fromJson(e as Map<String, dynamic>)).toList()
          : const [];

      final resolvedExperienceMode = resolveInitialExperienceMode(
        savedModeName: experienceStr,
        hasLegacyAdvancedConfig:
            loadedCustomRules.isNotEmpty || loadedChains.isNotEmpty || inboundMode == InboundMode.tun,
      );

      state = state.copyWith(
        edition: edition,
        userExperienceMode: resolvedExperienceMode,
        routingMode: routingMode,
        inboundMode: inboundMode,
        perAppProxyMode: perAppMode,
        fakeIpEnabled: fakeIp,
        preferIpv4Only: preferIpv4Only,
        blockAdsEnabled: blockAds,
        customRules: loadedCustomRules,
        autoKillSwitchProtection: killSwitch,
        allowLan: allowLan,
        showTraySpeed: showTraySpeed,
        sortByLatency: sortByLatency,
        autoCheckUpdate: autoCheckUpdate,
        skippedUpdateVersion: skippedUpdateVersion,
        autoSelectLowestLatency: autoLowest,
        autoSelectAllLines: autoAll,
        autoSelectLineIds: autoLineIds,
        selectedGroup: autoLowest ? 'auto' : (savedGroup ?? 'manual'),
        chains: loadedChains.isNotEmpty ? loadedChains : null,
      );

      AppSkin? skin;
      if (skinStr != null) {
        skin = AppSkin.values.where((s) => s.name == skinStr).firstOrNull;
      }

      List<ProxyNode>? loadedNodes;
      if (savedNodesRaw != null && savedNodesRaw.isNotEmpty) {
        final rawList = savedNodesRaw.map((e) => ProxyNode.fromJson(e as Map<String, dynamic>)).toList();
        // 自动清洗掉早期残留的 .example.com 演示节点（若已有真实节点）及重复节点
        final hasReal = rawList.any((n) => !n.server.endsWith('.example.com'));
        final Set<String> seenKey = {};
        loadedNodes = [];
        for (final n in rawList) {
          if (hasReal && n.server.endsWith('.example.com')) continue;
          if (n.transportType.toLowerCase() == 'kcp') continue;
          final dedupKey = '${n.profileId}|${n.name}|${n.server}|${n.serverPort}';
          if (seenKey.add(dedupKey)) {
            loadedNodes.add(n);
          }
        }
      }

      List<SubscriptionProfile>? loadedProfiles;
      if (savedProfilesRaw != null && savedProfilesRaw.isNotEmpty) {
        final rawProfs = savedProfilesRaw
            .map((e) => SubscriptionProfile.fromJson(e as Map<String, dynamic>))
            .toList();
        // 按订阅 URL 或名称去重，清理之前多次更新产生的重复卡片
        final Set<String> seenProf = {};
        loadedProfiles = [];
        for (final pr in rawProfs) {
          if (loadedNodes != null &&
              loadedNodes.every((n) => !n.server.endsWith('.example.com')) &&
              (pr.id == 'sub-1' || pr.id == 'sub-2' || pr.id == 'demo-profile')) {
            continue;
          }
          final key = pr.url ?? pr.name;
          if (seenProf.add(key)) {
            loadedProfiles.add(pr);
          }
        }
      }

      if (loadedNodes != null && loadedNodes.isNotEmpty) {
        // 严格保护用户手动新增/单条导入的自建节点 (profileId == 'local')，绝不归并到远程订阅中
        if (loadedProfiles != null && loadedProfiles.isNotEmpty) {
          final validProfIds = {...loadedProfiles.map((p) => p.id), 'local'};
          final fallbackProfId = loadedProfiles.first.id;
          final Map<String, ProxyNode> uniqueByEndpoint = {};
          for (final n in loadedNodes) {
            final isManualOrLocal = n.profileId == 'local' ||
                n.multiplier == '自建' ||
                n.id.startsWith('manual_') ||
                n.id.startsWith('local_');
            final normalized = isManualOrLocal
                ? n.copyWith(profileId: 'local')
                : (validProfIds.contains(n.profileId) ? n : n.copyWith(profileId: fallbackProfId));
            uniqueByEndpoint.putIfAbsent(
              '${normalized.profileId}|${normalized.name}|${normalized.server}|${normalized.serverPort}',
              () => normalized,
            );
          }
          loadedNodes = uniqueByEndpoint.values.toList();
        }

        final restoredSelectedId = resolveRestoredSelectedId(
          nodes: loadedNodes,
          chains: loadedChains,
          savedNodeId: savedNodeId,
          savedNodeKey: savedNodeKey,
        );

        state = state.copyWith(
          skin: skin,
          nodes: loadedNodes,
          profiles: (loadedProfiles != null && loadedProfiles.isNotEmpty) ? loadedProfiles : state.profiles,
          selectedNodeId: restoredSelectedId,
        );
        await _persistState();
        unawaited(resolveNodesIpLocations());
      } else if (skin != null) {
        state = state.copyWith(skin: skin);
      }
      _pushDesktopTrayState(force: true);
    } catch (_) {}
  }

  Future<void> _persistState() async {
    final activeRegularNode = state.selectedNodeId == null
        ? null
        : state.nodes.where((n) => n.id == state.selectedNodeId).firstOrNull;
    await AppFileHelper.writePersistedState({
      'skin': state.skin.name,
      'edition': state.edition.name,
      'user_experience_mode': state.userExperienceMode.name,
      'routing_mode': state.routingMode.name,
      'inbound_mode': state.inboundMode.name,
      'per_app_proxy_mode': state.perAppProxyMode.name,
      'fake_ip_enabled': state.fakeIpEnabled,
      'prefer_ipv4_only': state.preferIpv4Only,
      'block_ads_enabled': state.blockAdsEnabled,
      'auto_kill_switch': state.autoKillSwitchProtection,
      'allow_lan': state.allowLan,
      'show_tray_speed': state.showTraySpeed,
      'sort_by_latency': state.sortByLatency,
      'selected_group': state.selectedGroup,
      'selected_node_id': state.selectedNodeId,
      'selected_node_key': activeRegularNode != null ? ProxyChain.nodeKey(activeRegularNode) : '',
      'auto_check_update': state.autoCheckUpdate,
      'skipped_update_version': state.skippedUpdateVersion,
      'auto_select_lowest_latency': state.autoSelectLowestLatency,
      'auto_select_all_lines': state.autoSelectAllLines,
      'auto_select_line_ids': state.autoSelectLineIds,
      'saved_nodes': state.nodes.map((n) => n.toJson()).toList(),
      'saved_profiles': state.profiles.map((p) => p.toJson()).toList(),
      'saved_chains': state.chains.map((c) => c.toJson()).toList(),
      'custom_rules': state.customRules.map((r) => r.toJson()).toList(),
    });
  }

  void setSkin(AppSkin skin) {
    state = state.copyWith(skin: skin);
    _persistState();
  }

  void setEdition(ProductEdition edition) {
    state = state.copyWith(edition: edition);
    _persistState();
  }

  void setUserExperienceMode(UserExperienceMode mode) {
    state = state.copyWith(userExperienceMode: mode);
    _persistState();
  }

  CompilerOptions _currentCompilerOptions() {
    final isMobile = Platform.isAndroid || Platform.isIOS;
    return CompilerOptions(
      inboundMode: state.inboundMode,
      routingMode: state.routingMode,
      fakeIpEnabled: state.fakeIpEnabled,
      preferIpv4Only: state.preferIpv4Only,
      allowLan: state.allowLan,
      blockAdsEnabled: state.blockAdsEnabled,
      mixedPort: state.mixedPort,
      clashApiPort: _clashApi.port,
      isMobilePlatform: isMobile,
      isAndroidPlatform: Platform.isAndroid,
      isMacOsPlatform: Platform.isMacOS,
      iosLowMemoryMode: Platform.isIOS,
      perAppProxyMode: state.perAppProxyMode,
      customRules: state.customRules,
      localRulesDir: CoreEngineBridge.locateLocalRulesDir(),
      autoSelectLowestLatency: state.autoSelectLowestLatency,
      autoSelectAllLines: state.autoSelectAllLines,
      autoSelectLineIds: state.autoSelectLineIds,
    );
  }

  /// 一键开启 / 断开代理连接
  Future<String> toggleConnection() async {
    if (state.connecting) return '正在切换连接状态...';

    if (state.connected) {
      state = state.copyWith(connecting: true);
      if (state.runningRealCore) {
        await _clashApi.closeAllConnections();
      }
      await _engine.stop();
      _stopTelemetryLoop();
      _consecutiveLiveLatencyFailures = 0;
      state = state.copyWith(
        connected: false,
        connecting: false,
        runningRealCore: false,
        downSpeedKB: 0,
        upSpeedKB: 0,
        liveLatencyMs: -1,
        liveLatencyProbing: false,
        liveLatencyTcpOnly: false,
        liveLatencyHistory: const [],
        exitIpInfo: '',
        clearAutoSelectedTag: true,
        statusBannerMessage: '已安全断开代理并还原系统网络',
      );
      _pushDesktopTrayState(force: true);
      return '已安全断开代理并还原系统网络';
    }

    final realNodes = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
    if (realNodes.isEmpty) {
      return '请先点击左下角「导入订阅 / 扫码识图」添加真实节点后再开启连接';
    }

    state = state.copyWith(connecting: true);
    final ports = await _engine.prepareDesktopPorts(
      preferredMixedPort: state.mixedPort,
      preferredApiPort: _clashApi.port,
    );
    _clashApi = ClashApiClient(port: ports.apiPort);
    if (ports.mixedPort != state.mixedPort) {
      state = state.copyWith(mixedPort: ports.mixedPort);
    }

    _compiledAutoPoolSignature = _computeAutoPoolSignature();
    final compiledJson = SingBoxConfigCompiler.compileJsonString(
      nodes: realNodes,
      selectedNodeId: state.selectedNodeId,
      options: _currentCompilerOptions(),
      chains: state.chains,
    );

    final res = await _engine.start(
      compiledSingBoxJson: compiledJson,
      inboundMode: state.inboundMode,
      mixedPort: ports.mixedPort,
      perAppMode: state.perAppProxyMode,
    );

    final finalMessage = (res.success && ports.mixedPortChanged)
        ? '${res.message}（原端口已被占用，已自动切换至 127.0.0.1:${ports.mixedPort}）'
        : res.message;

    if (!res.success) {
      state = state.copyWith(
        connected: false,
        connecting: false,
        runningRealCore: false,
        statusBannerMessage: finalMessage,
      );
      return finalMessage;
    }

    state = state.copyWith(
      connected: true,
      connecting: false,
      runningRealCore: res.runningRealCore,
      uptimeSeconds: 0,
      liveLatencyMs: -1,
      liveLatencyProbing: false,
      liveLatencyTcpOnly: false,
      liveLatencyHistory: const [],
      statusBannerMessage: finalMessage,
    );
    _consecutiveLiveLatencyFailures = 0;
    if (res.runningRealCore) {
      // sing-box 的 cache.db 会持久化上次 Clash 模式并覆盖 default_mode，启动后强制同步一次确保与 UI 一致
      await _clashApi.updateRoutingMode(state.routingMode);
    }
    _startTelemetryLoop(useRealClashWs: res.runningRealCore);
    _pushDesktopTrayState(force: true);
    return finalMessage;
  }

  void _startTelemetryLoop({required bool useRealClashWs}) {
    _stopTelemetryLoop();

    if (useRealClashWs) {
      _wsTrafficSub = _clashApi.watchTraffic().listen((sample) {
        _recordTrafficTick(
          downKB: sample.downBytesPerSec / 1024.0,
          upKB: sample.upBytesPerSec / 1024.0,
        );
      }, onError: (_) {});
    }

    _telemetryTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!state.connected) return;
      state = state.copyWith(uptimeSeconds: state.uptimeSeconds + 1);

      if (state.runningRealCore) {
        if (state.uptimeSeconds % 4 == 0 && !_fetchingConnections) {
          _fetchingConnections = true;
          try {
            final liveConns = await _clashApi.fetchActiveConnections();
            if (state.connected) {
              state = state.copyWith(connections: liveConns);
            }
          } finally {
            _fetchingConnections = false;
          }
        }
        // 首次连接后第 1 秒以及之后每 30 秒自动刷新仪表盘实时延迟及自动优选命中节点
        if (state.uptimeSeconds == 1 || state.uptimeSeconds % 30 == 0) {
          unawaited(refreshLiveLatency());
          if (state.autoSelectLowestLatency) {
            unawaited(refreshAutoSelectedOutbound());
          }
        }
      } else {
        final nextDown = max(240.0, min(14500.0, (state.downSpeedKB == 0 ? 4800 : state.downSpeedKB) + (_rng.nextDouble() * 3200 - 1600)));
        final nextUp = max(60.0, min(2800.0, (state.upSpeedKB == 0 ? 720 : state.upSpeedKB) + (_rng.nextDouble() * 560 - 280)));
        _recordTrafficTick(downKB: nextDown, upKB: nextUp);
      }
    });
  }

  void _recordTrafficTick({required double downKB, required double upKB}) {
    final addDownBytes = (downKB * 1024).round();
    final addUpBytes = (upKB * 1024).round();
    final newDownHist = [...state.downHistory.skip(1), downKB];
    final newUpHist = [...state.upHistory.skip(1), upKB];

    final activeId = state.selectedNodeId;
    final hasTraffic = addDownBytes > 0 || addUpBytes > 0;
    final updatedNodes = (!hasTraffic || activeId == null)
        ? state.nodes
        : state.nodes.map((n) {
            if (n.id == activeId) {
              return n.copyWith(consumedBytes: n.consumedBytes + addDownBytes + addUpBytes);
            }
            return n;
          }).toList();

    state = state.copyWith(
      downSpeedKB: downKB,
      upSpeedKB: upKB,
      sessionDownBytes: state.sessionDownBytes + addDownBytes,
      sessionUpBytes: state.sessionUpBytes + addUpBytes,
      downHistory: newDownHist,
      upHistory: newUpHist,
      nodes: updatedNodes,
    );
    _pushDesktopTrayState();
  }

  void _stopTelemetryLoop() {
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
    _wsTrafficSub?.cancel();
    _wsTrafficSub = null;
  }

  /// 系统从休眠/锁屏唤醒后先等待网卡就绪并探测当前代理连通性，仅确认断流时才重载内核与 TUN DNS
  Future<void> handleSystemWake({String source = 'system'}) async {
    if (!state.connected || state.connecting || _recoveringFromWake) return;
    final now = DateTime.now();
    if (_lastWakeRecoveryAt != null && now.difference(_lastWakeRecoveryAt!).inSeconds < 20) {
      return;
    }

    _recoveringFromWake = true;
    _lastWakeRecoveryAt = now;
    try {
      // 等待 Wi-Fi 重新关联及 DHCP / 默认路由稳定
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      if (!state.connected || state.connecting) return;

      if (state.runningRealCore) {
        final probeMs = await ClashApiClient.probeLatencyViaLocalProxy(
          proxyPort: state.mixedPort,
          timeoutMs: 3000,
        );
        if (!state.connected || state.connecting) return;
        if (probeMs > 0) {
          unawaited(refreshLiveLatency(force: true));
          return;
        }
      }

      state = state.copyWith(statusBannerMessage: '检测到系统唤醒后网络中断，正在自动重连...');
      if (state.runningRealCore) {
        try {
          await _clashApi.closeAllConnections();
        } catch (_) {}
      }

      final realNodes = state.realNodes;
      if (realNodes.isEmpty) return;

      _stopTelemetryLoop();
      final ports = await _engine.prepareDesktopPorts(
        preferredMixedPort: state.mixedPort,
        preferredApiPort: _clashApi.port,
      );
      _clashApi = ClashApiClient(port: ports.apiPort);
      if (ports.mixedPort != state.mixedPort) {
        state = state.copyWith(mixedPort: ports.mixedPort);
      }

      _compiledAutoPoolSignature = _computeAutoPoolSignature();
      final compiledJson = SingBoxConfigCompiler.compileJsonString(
        nodes: realNodes,
        selectedNodeId: state.selectedNodeId,
        options: _currentCompilerOptions(),
        chains: state.chains,
      );

      final res = await _engine.start(
        compiledSingBoxJson: compiledJson,
        inboundMode: state.inboundMode,
        mixedPort: ports.mixedPort,
        perAppMode: state.perAppProxyMode,
      );

      if (res.success) {
        state = state.copyWith(
          connected: true,
          runningRealCore: res.runningRealCore,
          liveLatencyMs: -1,
          liveLatencyProbing: false,
          statusBannerMessage: '系统唤醒后已自动恢复代理连接',
        );
        _consecutiveLiveLatencyFailures = 0;
        if (res.runningRealCore) {
          await _clashApi.updateRoutingMode(state.routingMode);
        }
        _startTelemetryLoop(useRealClashWs: res.runningRealCore);
        _pushDesktopTrayState(force: true);
      } else {
        state = state.copyWith(
          statusBannerMessage: '系统唤醒自动恢复失败：${res.message}',
        );
      }
    } finally {
      _recoveringFromWake = false;
    }
  }

  Future<void> setRoutingMode(RoutingMode mode) async {
    state = state.copyWith(routingMode: mode);
    unawaited(_persistState());
    _pushDesktopTrayState(force: true);
    if (state.connected && state.runningRealCore) {
      await _clashApi.updateRoutingMode(mode);
      await _clashApi.closeAllConnections();
    }
  }

  Future<String> setInboundMode(InboundMode mode) async {
    if ((Platform.isAndroid || Platform.isIOS) && mode == InboundMode.systemProxy) {
      return 'iOS 与 Android 统一使用系统 VPN (TUN) 接口全局接管';
    }
    final prevMode = state.inboundMode;
    state = state.copyWith(inboundMode: mode);
    if (state.connected) {
      await toggleConnection();
      final msg = await toggleConnection();
      if (!state.connected) {
        // 若因缺少管理员权限启动 TUN 失败，自动回退至原模式并恢复连接
        state = state.copyWith(inboundMode: prevMode);
        await toggleConnection();
      }
      await _persistState();
      _pushDesktopTrayState(force: true);
      return msg;
    }
    await _persistState();
    _pushDesktopTrayState(force: true);
    return '已切换为 ${mode.label}';
  }

  Future<String> setSelectedGroup(String group) async {
    if (group == 'auto') {
      return setAutoSelectLowestLatency(true);
    }
    if (group == 'manual') {
      return setAutoSelectLowestLatency(false);
    }
    state = state.copyWith(selectedGroup: group);
    unawaited(_persistState());
    return '已切换策略视图';
  }

  /// 开启或关闭「自动选择最低延迟线路」
  Future<String> setAutoSelectLowestLatency(bool enabled) async {
    state = state.copyWith(
      autoSelectLowestLatency: enabled,
      selectedGroup: enabled ? 'auto' : 'manual',
      clearAutoSelectedTag: !enabled,
    );
    await _persistState();

    if (state.connected && state.runningRealCore) {
      if (enabled) {
        if (_computeAutoPoolSignature() != _compiledAutoPoolSignature) {
          await toggleConnection();
          await toggleConnection();
        } else {
          await _clashApi.selectOutbound(groupTag: 'PROXY', outboundTag: 'AUTO-LOWEST');
          await _clashApi.closeAllConnections();
          unawaited(refreshAutoSelectedOutbound());
          unawaited(refreshLiveLatency());
        }
      } else {
        final targetId = state.selectedNodeId;
        String? targetTag = targetId == null ? null : SingBoxConfigCompiler.buildChainTagMap(state.chains)[targetId];
        if (targetTag == null && targetId != null) {
          targetTag = SingBoxConfigCompiler.buildUniqueTagMap(state.realNodes)[targetId];
        }
        if (targetTag != null) {
          await _clashApi.selectOutbound(groupTag: 'PROXY', outboundTag: targetTag);
        } else {
          await _clashApi.selectOutbound(groupTag: 'PROXY', outboundTag: 'AUTO-BEST');
        }
        await _clashApi.closeAllConnections();
        unawaited(refreshLiveLatency());
      }
    }

    if (!enabled) {
      return '已关闭自动选择最低延迟线路，切回手动指定线路';
    }
    final count = state.activeAutoSelectPoolCount;
    return '已开启自动选择最低延迟线路（候选 $count 条线路）';
  }

  /// 更新自动选择最低延迟的候选线路池
  Future<String> updateAutoSelectPool({
    required bool useAllLines,
    required List<String> selectedLineIds,
  }) async {
    final validNodeIds = state.realNodes.map((n) => n.id).toSet();
    final validChainIds = state.chains.map((c) => c.id).toSet();
    final validIds = selectedLineIds
        .where((id) => validNodeIds.contains(id) || validChainIds.contains(id))
        .toSet()
        .toList();

    if (!useAllLines && validIds.isEmpty) {
      return '请至少选择 1 条候选线路，或开启「默认全部线路」';
    }

    state = state.copyWith(
      autoSelectAllLines: useAllLines,
      autoSelectLineIds: useAllLines ? const [] : validIds,
    );
    await _persistState();

    if (state.connected && state.autoSelectLowestLatency) {
      await toggleConnection();
      await toggleConnection();
      unawaited(refreshAutoSelectedOutbound());
    }

    return useAllLines
        ? '已更新自动切换候选池：默认全部线路（共 ${state.totalAvailableLinesCount} 条）'
        : '已更新自动切换候选池：已自选 ${validIds.length} 条线路';
  }

  /// 同步查询 AUTO-LOWEST 当前实际选中的出站 Tag
  Future<void> refreshAutoSelectedOutbound() async {
    if (!state.connected || !state.runningRealCore || !state.autoSelectLowestLatency) return;
    final currentTag = await _clashApi.fetchGroupCurrentOutbound('AUTO-LOWEST');
    if (mountedOrActive(currentTag)) {
      state = state.copyWith(autoSelectedOutboundTag: currentTag);
    }
  }

  bool mountedOrActive(String? tag) => tag != null && tag.isNotEmpty && state.connected && state.autoSelectLowestLatency;

  Future<void> selectNode(String nodeId) async {
    _consecutiveLiveLatencyFailures = 0;
    state = state.copyWith(
      selectedNodeId: nodeId,
      selectedGroup: 'manual',
      autoSelectLowestLatency: false,
      clearAutoSelectedTag: true,
      liveLatencyMs: -1,
    );
    await _persistState();
    if (state.connected && state.runningRealCore) {
      String? targetTag = SingBoxConfigCompiler.buildChainTagMap(state.chains)[nodeId];
      if (targetTag == null) {
        final realNodes = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
        targetTag = SingBoxConfigCompiler.buildUniqueTagMap(realNodes)[nodeId];
      }
      if (targetTag != null) {
        await _clashApi.selectOutbound(groupTag: 'PROXY', outboundTag: targetTag);
        await _clashApi.closeAllConnections();
        unawaited(refreshLiveLatency(force: true));
      }
    }
  }

  /// 新建链式代理（前置 → 落地）
  Future<String> addChain({
    required String name,
    required String frontNodeId,
    required String landingNodeId,
  }) async {
    if (frontNodeId == landingNodeId) return '前置代理与落地代理不能是同一个节点';
    final landing = state.nodes.where((n) => n.id == landingNodeId).firstOrNull;
    if (landing == null) return '请选择有效的落地节点';
    final front = state.nodes.where((n) => n.id == frontNodeId).firstOrNull;
    if (frontNodeId != ProxyChain.autoBestId && front == null) return '请选择有效的前置节点';

    final chain = ProxyChain(
      id: 'chain_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim().isEmpty ? '${front?.name ?? '自动选优'} → ${landing.name}' : name.trim(),
      frontNodeId: frontNodeId,
      frontKey: front == null ? '' : ProxyChain.nodeKey(front),
      landingNodeId: landingNodeId,
      landingKey: ProxyChain.nodeKey(landing),
    );
    state = state.copyWith(
      chains: [...state.chains, chain],
      selectedNodeId: chain.id,
      selectedGroup: 'manual',
    );
    await _persistState();
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return '已创建链式代理「${chain.name}」并设为当前出口';
  }

  Future<String> updateChain({
    required String chainId,
    required String name,
    required String frontNodeId,
    required String landingNodeId,
  }) async {
    if (frontNodeId == landingNodeId) return '前置代理与落地代理不能是同一个节点';
    final landing = state.nodes.where((n) => n.id == landingNodeId).firstOrNull;
    if (landing == null) return '请选择有效的落地节点';
    final front = state.nodes.where((n) => n.id == frontNodeId).firstOrNull;
    if (frontNodeId != ProxyChain.autoBestId && front == null) return '请选择有效的前置节点';

    final resolvedName =
        name.trim().isEmpty ? '${front?.name ?? '自动选优'} → ${landing.name}' : name.trim();
    final updated = state.chains.map((c) {
      if (c.id != chainId) return c;
      return c.copyWith(
        name: resolvedName,
        frontNodeId: frontNodeId,
        frontKey: front == null ? '' : ProxyChain.nodeKey(front),
        landingNodeId: landingNodeId,
        landingKey: ProxyChain.nodeKey(landing),
      );
    }).toList();

    final clearedLatency = Map<String, int>.from(state.chainLatency)..remove(chainId);
    state = state.copyWith(chains: updated, chainLatency: clearedLatency);
    await _persistState();
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return '已更新链式代理「$resolvedName」';
  }

  /// 对单条链式代理执行测速并更新其延迟
  Future<String> testSingleChain(String chainId) async {
    final chain = state.chains.where((c) => c.id == chainId).firstOrNull;
    if (chain == null) return '未找到该链式代理';

    int delayMs = -2;
    if (state.connected && state.runningRealCore) {
      final tagMap = SingBoxConfigCompiler.buildChainTagMap(state.chains);
      final tag = tagMap[chainId];
      if (tag != null) {
        final measured = await _clashApi.testNodeUrlDelayWithFallback(tag, timeoutMs: 8500);
        delayMs = measured > 0 ? measured : -2;
      }
    } else {
      final landing = ProxyChain.resolveNode(state.nodes, chain.landingNodeId, chain.landingKey);
      if (landing != null) {
        final landMs = await _tcpPingNode(landing);
        int frontMs = -1;
        if (chain.frontNodeId == ProxyChain.autoBestId) {
          final real = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
          final positives = real.where((n) => n.latencyMs > 0).map((n) => n.latencyMs).toList();
          if (positives.isNotEmpty) {
            positives.sort();
            frontMs = positives.first;
          } else if (real.isNotEmpty) {
            frontMs = await _tcpPingNode(real.first);
          }
        } else {
          final front = ProxyChain.resolveNode(state.nodes, chain.frontNodeId, chain.frontKey);
          if (front != null) frontMs = await _tcpPingNode(front);
        }
        if (frontMs > 0 && landMs > 0) {
          delayMs = frontMs + landMs;
        }
      }
    }

    final nextMap = Map<String, int>.from(state.chainLatency);
    nextMap[chainId] = delayMs;
    state = state.copyWith(chainLatency: nextMap);
    return delayMs > 0
        ? '链式代理「${chain.name}」测速完成：$delayMs ms'
        : '链式代理「${chain.name}」测速超时';
  }

  Future<String> removeChain(String chainId) async {
    final wasSelected = state.selectedNodeId == chainId;
    final nextMap = Map<String, int>.from(state.chainLatency)..remove(chainId);
    final nextAutoIds = state.autoSelectLineIds.where((id) => id != chainId).toList();
    final nextUseAll = state.autoSelectAllLines || nextAutoIds.isEmpty;
    state = state.copyWith(
      chains: state.chains.where((c) => c.id != chainId).toList(),
      chainLatency: nextMap,
      autoSelectAllLines: nextUseAll,
      autoSelectLineIds: nextUseAll ? const [] : nextAutoIds,
      selectedNodeId: wasSelected && state.nodes.isNotEmpty ? state.nodes.first.id : null,
    );
    await _persistState();
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return '已删除链式代理';
  }

  void toggleSortByLatency() {
    state = state.copyWith(sortByLatency: !state.sortByLatency);
    unawaited(_persistState());
  }

  Future<int> _tcpPingNode(ProxyNode node) async {
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        node.server,
        node.serverPort,
        timeout: const Duration(milliseconds: 2800),
      );
      sw.stop();
      await socket.close();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return -2;
    }
  }

  /// 并发执行全节点与全部链式代理的真连接 URL-Test 测速
  Future<void> runUrlLatencyTests() async {
    if (state.testingLatency) return;
    state = state.copyWith(testingLatency: true);

    final realNodes = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
    final tagMap = SingBoxConfigCompiler.buildUniqueTagMap(realNodes);
    final chainTagMap = SingBoxConfigCompiler.buildChainTagMap(state.chains);

    // 1. 并发测速所有普通节点与（若已连接）所有链式代理
    final nodeFuture = Future.wait(state.nodes.map((node) async {
      if (node.server.endsWith('.example.com')) return node;

      if (state.connected && state.runningRealCore) {
        final tag = tagMap[node.id];
        if (tag != null) {
          final delay = await _clashApi.testNodeUrlDelayWithFallback(tag, timeoutMs: 5500);
          return node.copyWith(latencyMs: delay > 0 ? delay : -2);
        }
      }
      final tcpMs = await _tcpPingNode(node);
      return node.copyWith(latencyMs: tcpMs > 0 ? tcpMs : -2);
    }));

    Future<Map<String, int>>? connectedChainsFuture;
    if (state.connected && state.runningRealCore && state.chains.isNotEmpty) {
      connectedChainsFuture = Future.wait(state.chains.map((c) async {
        final tag = chainTagMap[c.id];
        if (tag == null) return MapEntry(c.id, -2);
        final delay = await _clashApi.testNodeUrlDelayWithFallback(tag, timeoutMs: 8500);
        return MapEntry(c.id, delay > 0 ? delay : -2);
      })).then(Map.fromEntries);
    }

    final updatedNodes = await nodeFuture;

    // 2. 汇总链式代理延迟（已连接取真连接 HTTP 204 测速；未连接按前置+落地 TCP 估算）
    Map<String, int> updatedChainLatencies = Map.from(state.chainLatency);
    if (connectedChainsFuture != null) {
      updatedChainLatencies = await connectedChainsFuture;
    } else if (state.chains.isNotEmpty) {
      final positiveDelays =
          updatedNodes.where((n) => !n.server.endsWith('.example.com') && n.latencyMs > 0).map((n) => n.latencyMs).toList()
            ..sort();
      final bestFrontMs = positiveDelays.isNotEmpty ? positiveDelays.first : -1;

      for (final c in state.chains) {
        final landing = ProxyChain.resolveNode(updatedNodes, c.landingNodeId, c.landingKey);
        final landMs = landing?.latencyMs ?? -1;
        int frontMs;
        if (c.frontNodeId == ProxyChain.autoBestId) {
          frontMs = bestFrontMs;
        } else {
          final front = ProxyChain.resolveNode(updatedNodes, c.frontNodeId, c.frontKey);
          frontMs = front?.latencyMs ?? -1;
        }
        updatedChainLatencies[c.id] = (frontMs > 0 && landMs > 0) ? (frontMs + landMs) : -2;
      }
    }

    state = state.copyWith(
      nodes: updatedNodes,
      chainLatency: updatedChainLatencies,
      testingLatency: false,
    );
    _persistState();
    unawaited(resolveNodesIpLocations());
    if (state.connected && state.runningRealCore && state.autoSelectLowestLatency) {
      await _clashApi.testNodeUrlDelayWithFallback('AUTO-LOWEST', timeoutMs: 8500);
      await refreshAutoSelectedOutbound();
    }
    if (state.connected && state.runningRealCore) {
      await refreshLiveLatency(force: true);
    }
  }

  bool _resolvingIpLocations = false;

  /// 批量解析节点真实服务器 IP 及其物理国家/城市归属地（支持域名先 DNS 解析再批量查 ip-api）
  Future<void> resolveNodesIpLocations({bool forceAll = false}) async {
    if (_resolvingIpLocations) return;
    final pending = state.nodes.where((n) {
      if (n.server.endsWith('.example.com') || n.server.isEmpty) return false;
      if (forceAll) return true;
      return n.ipLocation == null || n.ipLocation!.isEmpty;
    }).toList();
    if (pending.isEmpty) return;

    _resolvingIpLocations = true;
    try {
      // 1. 去重所有待查询的 host，域名先并行解析为真实 IPv4
      final uniqueHosts = pending.map((n) => n.server.trim()).toSet().toList();
      final Map<String, String> hostToIp = {};
      await Future.wait(uniqueHosts.map((host) async {
        final parsed = InternetAddress.tryParse(host);
        if (parsed != null) {
          hostToIp[host] = parsed.address;
          return;
        }
        try {
          final addrs = await InternetAddress.lookup(host, type: InternetAddressType.IPv4)
              .timeout(const Duration(seconds: 3));
          if (addrs.isNotEmpty) {
            hostToIp[host] = addrs.first.address;
          }
        } catch (_) {}
      }));

      final uniqueIps = hostToIp.values.toSet().toList();
      if (uniqueIps.isEmpty) return;

      // 2. 分批调用 ip-api.com/batch（每批最多 90 个 IP，单次请求毫秒级返回中文归属地与国家码）
      final Map<String, ({String location, String code})> ipGeoMap = {};
      for (int i = 0; i < uniqueIps.length; i += 90) {
        final chunk = uniqueIps.sublist(i, min(i + 90, uniqueIps.length));
        try {
          final res = await http
              .post(
                Uri.parse('http://ip-api.com/batch?lang=zh-CN&fields=status,query,country,countryCode,city'),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode(chunk),
              )
              .timeout(const Duration(seconds: 8));
          if (res.statusCode == 200) {
            final list = jsonDecode(res.body) as List<dynamic>;
            for (final item in list) {
              if (item is! Map<String, dynamic>) continue;
              if (item['status'] != 'success') continue;
              final ip = (item['query'] ?? '').toString();
              final country = (item['country'] ?? '').toString().trim();
              final city = (item['city'] ?? '').toString().trim();
              final cc = (item['countryCode'] ?? '').toString().trim().toUpperCase();
              if (ip.isEmpty || country.isEmpty) continue;
              final loc = (city.isNotEmpty && city != country) ? '$country · $city' : country;
              ipGeoMap[ip] = (location: loc, code: cc.isNotEmpty ? cc : 'GL');
            }
          }
        } catch (_) {}
      }

      if (ipGeoMap.isEmpty) return;

      // 3. 回写节点真实归属地与国家码并持久化
      final updatedNodes = state.nodes.map((n) {
        final ip = hostToIp[n.server.trim()];
        if (ip == null) return n;
        final geo = ipGeoMap[ip];
        if (geo == null) return n;
        return n.copyWith(
          regionCode: geo.code,
          ipLocation: geo.location,
          resolvedIp: ip,
        );
      }).toList();

      state = state.copyWith(nodes: updatedNodes);
      await _persistState();
    } finally {
      _resolvingIpLocations = false;
    }
  }

  /// 导入订阅 URL 或 粘贴的节点内容（支持存在相同 URL 时原地更新替换，不产生重复节点）
  Future<String> importFromUrlOrRawText({
    required String rawInput,
    String? customName,
    String? existingProfileId,
  }) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return '输入内容不能为空';

    if ((trimmed.startsWith('https://') || trimmed.startsWith('http://')) &&
        !trimmed.contains('\n')) {
      try {
        final res = await http.get(
          Uri.parse(trimmed),
          headers: {'User-Agent': 'CatchMeProxy/1.0 (ClashMeta; sing-box)'},
        ).timeout(const Duration(seconds: 15));

        if (res.statusCode != 200) {
          return '订阅拉取失败: HTTP ${res.statusCode}';
        }

        final matchedExisting = state.profiles
            .where((p) => p.id == existingProfileId || p.url == trimmed)
            .firstOrNull;
        final profileId = matchedExisting?.id ?? 'sub_${DateTime.now().millisecondsSinceEpoch}';

        final parsed = UnifiedProfileParser.parseContent(res.body, profileId: profileId);
        final supportedNodes =
            parsed.nodes.where((n) => n.transportType.toLowerCase() != 'kcp').toList();
        if (supportedNodes.isEmpty) {
          return '订阅返回内容未解析出兼容节点';
        }

        final userInfoHeader = res.headers['subscription-userinfo'] ?? res.headers['Subscription-Userinfo'];
        final quota = SubscriptionProfile.parseUserInfoHeader(userInfoHeader);

        final newProfile = SubscriptionProfile(
          id: profileId,
          name: (customName?.trim().isNotEmpty == true)
              ? customName!.trim()
              : (matchedExisting?.name ?? '高速订阅 (${supportedNodes.length}节点)'),
          sourceFormat: parsed.detectedFormat,
          url: trimmed,
          uploadBytes: quota?.upload ?? 0,
          downloadBytes: quota?.download ?? 0,
          totalBytes: (quota != null && quota.total > 0) ? quota.total : 536870912000,
          expireAt: quota?.expire ?? DateTime.now().add(const Duration(days: 30)),
          updatedAt: DateTime.now(),
          active: true,
        );

        // 移除初始示例配置与该订阅的旧节点，做到干净原地更新
        final otherProfiles = state.profiles
            .where((p) => p.id != profileId && p.id != 'demo-profile' && p.url != trimmed)
            .map((p) => p.copyWith(active: false))
            .toList();

        // 仅替换当前正在更新的订阅旧节点，100% 完整保留用户自建/手动添加的 local 节点及其他订阅节点
        final localCustomNodes = state.nodes
            .where((n) =>
                !n.server.endsWith('.example.com') &&
                (n.profileId == 'local' || n.multiplier == '自建' || n.id.startsWith('manual_') || n.id.startsWith('local_')))
            .map((n) => n.copyWith(profileId: 'local'))
            .toList();

        final otherSubNodes = state.nodes
            .where((n) =>
                n.profileId != profileId &&
                n.profileId != 'local' &&
                n.multiplier != '自建' &&
                !n.id.startsWith('manual_') &&
                !n.id.startsWith('local_') &&
                !n.server.endsWith('.example.com'))
            .toList();

        final mergedNodes = [...localCustomNodes, ...supportedNodes, ...otherSubNodes];
        state = state.copyWith(
          profiles: [newProfile, ...otherProfiles],
          nodes: mergedNodes,
          selectedNodeId: state.selectedNodeId ?? supportedNodes.first.id,
        );
        await _persistState();
        unawaited(resolveNodesIpLocations());

        // 如果当前正处于连接状态，自动用最新节点热重载内核
        if (state.connected) {
          await toggleConnection();
          await toggleConnection();
        }
        return '成功同步「${newProfile.name}」，共 ${supportedNodes.length} 个可用节点';
      } catch (e) {
        return '拉取订阅网络请求异常: $e';
      }
    }

    final parsed = UnifiedProfileParser.parseContent(trimmed, profileId: 'local');
    if (parsed.nodes.isEmpty) {
      return '未能识别该配置或节点链接，请检查协议格式';
    }
    final kcpOnly = parsed.nodes.every((n) => n.transportType.toLowerCase() == 'kcp');
    if (kcpOnly) {
      return '提示：sing-box 内核不支持旧版 mKCP (kcp) 传输协议，请使用 TCP/WS/gRPC/Reality/HY2/TUIC 节点';
    }

    final validNewNodes = parsed.nodes.where((n) => n.transportType.toLowerCase() != 'kcp').toList();
    final existingReal = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
    final updatedNodes = [...validNewNodes, ...existingReal];

    state = state.copyWith(
      nodes: updatedNodes,
      selectedNodeId: validNewNodes.first.id,
    );
    await _persistState();
    return '成功导入 ${validNewNodes.length} 个节点 (${parsed.detectedFormat}) 并设为当前节点';
  }

  Future<String> addManualNode(ProxyNode node) async {
    final existingReal = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
    final updated = [node, ...existingReal];
    state = state.copyWith(
      nodes: updated,
      selectedNodeId: node.id,
    );
    await _persistState();
    unawaited(resolveNodesIpLocations());
    return '已保存自建节点「${node.name}」(${node.protocolBadge})';
  }

  /// 更新任意已有节点配置，同步刷新引用它的链式代理并热重载内核
  Future<String> updateNode(ProxyNode updatedNode) async {
    final oldNode = state.nodes.where((n) => n.id == updatedNode.id).firstOrNull;
    final serverChanged = oldNode == null || oldNode.server != updatedNode.server;
    final normalized = serverChanged ? updatedNode.copyWith(clearGeo: true) : updatedNode;

    final updatedNodes = state.nodes.map((n) => n.id == normalized.id ? normalized : n).toList();
    final newKey = ProxyChain.nodeKey(normalized);
    final updatedChains = state.chains.map((c) {
      final updateFront = c.frontNodeId == normalized.id;
      final updateLanding = c.landingNodeId == normalized.id;
      if (!updateFront && !updateLanding) return c;
      return c.copyWith(
        frontKey: updateFront ? newKey : null,
        landingKey: updateLanding ? newKey : null,
      );
    }).toList();

    state = state.copyWith(nodes: updatedNodes, chains: updatedChains);
    await _persistState();
    if (serverChanged) {
      unawaited(resolveNodesIpLocations());
    }
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return '已更新节点「${normalized.name}」(${normalized.protocolBadge})';
  }

  /// 删除指定节点，并自动切换选中或重载内核
  Future<String> deleteNode(String nodeId) async {
    final target = state.nodes.where((n) => n.id == nodeId).firstOrNull;
    if (target == null) return '未找到该节点';

    final remaining = state.nodes.where((n) => n.id != nodeId).toList();
    final nextSelected = state.selectedNodeId == nodeId
        ? (remaining.isNotEmpty ? remaining.first.id : null)
        : state.selectedNodeId;
    final nextAutoIds = state.autoSelectLineIds.where((id) => id != nodeId).toList();
    final nextUseAll = state.autoSelectAllLines || nextAutoIds.isEmpty;

    state = state.copyWith(
      nodes: remaining,
      selectedNodeId: nextSelected,
      autoSelectAllLines: nextUseAll,
      autoSelectLineIds: nextUseAll ? const [] : nextAutoIds,
    );
    await _persistState();

    if (state.connected) {
      final hasRealLeft = remaining.any((n) => !n.server.endsWith('.example.com'));
      await toggleConnection();
      if (hasRealLeft) {
        await toggleConnection();
      }
    }
    return '已删除节点「${target.name}」';
  }

  /// 编辑订阅名称与订阅地址
  Future<String> updateProfile({
    required String profileId,
    required String name,
    String? url,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return '订阅名称不能为空';
    final updated = state.profiles.map((p) {
      if (p.id != profileId) return p;
      return p.copyWith(
        name: trimmedName,
        url: url?.trim(),
      );
    }).toList();
    state = state.copyWith(profiles: updated);
    await _persistState();
    return '已更新订阅「$trimmedName」';
  }

  /// 删除订阅及仅属于该订阅的节点（保留自建/手动节点）
  Future<String> deleteProfile(String profileId) async {
    final target = state.profiles.where((p) => p.id == profileId).firstOrNull;
    if (target == null) return '未找到该订阅';

    final remainingProfiles = state.profiles.where((p) => p.id != profileId).toList();
    if (target.active && remainingProfiles.isNotEmpty) {
      remainingProfiles[0] = remainingProfiles[0].copyWith(active: true);
    }

    final remainingNodes = state.nodes.where((n) => n.profileId != profileId).toList();
    final validRemainingIds = {
      ...remainingNodes.map((n) => n.id),
      ...state.chains.map((c) => c.id),
    };
    final nextAutoIds = state.autoSelectLineIds.where(validRemainingIds.contains).toList();
    final nextUseAll = state.autoSelectAllLines || nextAutoIds.isEmpty;
    final selectedRemoved =
        state.selectedNodeId != null && !remainingNodes.any((n) => n.id == state.selectedNodeId);

    state = state.copyWith(
      profiles: remainingProfiles,
      nodes: remainingNodes,
      autoSelectAllLines: nextUseAll,
      autoSelectLineIds: nextUseAll ? const [] : nextAutoIds,
      selectedNodeId: selectedRemoved ? remainingNodes.firstOrNull?.id : state.selectedNodeId,
    );
    await _persistState();

    if (state.connected) {
      final hasRealLeft = remainingNodes.any((n) => !n.server.endsWith('.example.com'));
      await toggleConnection();
      if (hasRealLeft) {
        await toggleConnection();
      }
    }
    return '已删除订阅「${target.name}」';
  }

  void activateProfile(String profileId) {
    final updated = state.profiles.map((p) => p.copyWith(active: p.id == profileId)).toList();
    final firstNodeOfProfile = state.nodes.where((n) => n.profileId == profileId).firstOrNull;
    state = state.copyWith(
      profiles: updated,
      selectedNodeId: firstNodeOfProfile?.id ?? state.selectedNodeId,
    );
    _persistState();
  }

  Future<String> refreshProfile(String profileId) async {
    final target = state.profiles.where((p) => p.id == profileId).firstOrNull;
    if (target == null) return '未找到该订阅';
    if (target.url != null && target.url!.startsWith('http')) {
      return importFromUrlOrRawText(
        rawInput: target.url!,
        customName: target.name,
        existingProfileId: target.id,
      );
    }
    final updated = state.profiles.map((p) {
      if (p.id == profileId) return p.copyWith(updatedAt: DateTime.now());
      return p;
    }).toList();
    state = state.copyWith(profiles: updated);
    await _persistState();
    return '本地节点组「${target.name}」状态已刷新';
  }

  Future<void> resetAllConnections() async {
    if (state.connected && state.runningRealCore) {
      await _clashApi.closeAllConnections();
    }
  }

  void updateFakeIp(bool enabled) {
    state = state.copyWith(fakeIpEnabled: enabled);
    unawaited(_persistState());
  }

  void updateAutoKillSwitch(bool enabled) {
    state = state.copyWith(autoKillSwitchProtection: enabled);
    unawaited(_persistState());
  }

  void updateAllowLan(bool enabled) {
    state = state.copyWith(allowLan: enabled);
    unawaited(_persistState());
  }

  /// 开启或关闭 Windows / macOS 开机自启
  Future<String> updateLaunchAtStartup(bool enabled) async {
    if (!Platform.isWindows && !Platform.isMacOS) {
      return '开机自启仅适用于 Windows 与 macOS 桌面端';
    }
    final ok = await AppFileHelper.setLaunchAtStartup(enabled);
    if (ok) {
      state = state.copyWith(launchAtStartup: enabled);
      return enabled ? '已开启系统开机自动启动' : '已关闭系统开机自动启动';
    }
    return '修改开机自启设置失败，请检查系统权限';
  }

  /// 刷新当前实际激活叶子节点/链路的实时延迟（本地代理直连探针 -> Clash API 回退 -> 节点 TCP 保底 + 历史采样）
  Future<int> refreshLiveLatency({bool force = false}) async {
    if (!state.connected || !state.runningRealCore) return -1;
    if (_refreshingLiveLatency && !force) return state.liveLatencyMs;

    _refreshingLiveLatency = true;
    state = state.copyWith(liveLatencyProbing: true);

    List<int> appendHistory(List<int> prev, int sample) {
      final next = [...prev, sample];
      return next.length > 8 ? next.sublist(next.length - 8) : next;
    }

    try {
      final leafTag = await _clashApi.resolveActiveLeafOutboundTag('PROXY');
      if (!state.connected || !state.runningRealCore) return -1;

      final targetTag = (leafTag != null && leafTag.isNotEmpty) ? leafTag : 'PROXY';
      final isChain = targetTag.startsWith('⛓') || state.activeChain != null;

      String? syncedAutoTag;
      if (state.autoSelectLowestLatency &&
          leafTag != null &&
          leafTag.isNotEmpty &&
          leafTag != 'PROXY' &&
          leafTag != 'AUTO-LOWEST' &&
          leafTag != 'AUTO-BEST') {
        syncedAutoTag = leafTag;
      }

      // 1. 优先通过本机代理端口 (127.0.0.1:mixedPort) 直连探测轻量 204（绕开特殊字符节点名 404 问题）
      int delay = await ClashApiClient.probeLatencyViaLocalProxy(
        proxyPort: state.mixedPort,
        timeoutMs: isChain ? 6500 : 4500,
      );
      if (!state.connected) return -1;

      // 2. 若本机端口探针未命中，回退使用 Clash API 多端点 URL-Test
      if (delay <= 0) {
        delay = await _clashApi.testNodeUrlDelayWithFallback(
          targetTag,
          timeoutMs: isChain ? 8000 : 5000,
        );
        if (!state.connected) return -1;
      }

      final realList = state.realNodes;
      final nodeTagMap = SingBoxConfigCompiler.buildUniqueTagMap(realList);
      final chainTagMap = SingBoxConfigCompiler.buildChainTagMap(state.chains);

      String? matchedNodeId;
      for (final entry in nodeTagMap.entries) {
        if (entry.value == targetTag) {
          matchedNodeId = entry.key;
          break;
        }
      }
      String? matchedChainId;
      for (final entry in chainTagMap.entries) {
        if (entry.value == targetTag) {
          matchedChainId = entry.key;
          break;
        }
      }

      if (delay > 0) {
        _consecutiveLiveLatencyFailures = 0;
        final updatedNodes = matchedNodeId == null
            ? state.nodes
            : state.nodes.map((n) => n.id == matchedNodeId ? n.copyWith(latencyMs: delay) : n).toList();
        final updatedChainLatency = matchedChainId == null
            ? state.chainLatency
            : {...state.chainLatency, matchedChainId: delay};

        state = state.copyWith(
          liveLatencyMs: delay,
          liveLatencyTcpOnly: false,
          liveLatencyProbing: false,
          liveLatencyHistory: appendHistory(state.liveLatencyHistory, delay),
          autoSelectedOutboundTag: syncedAutoTag,
          nodes: updatedNodes,
          chainLatency: updatedChainLatency,
        );
        return delay;
      }

      // 3. HTTP 204 全未通时，探测底层服务器 TCP 握手作为保底诊断（区分仅出口 HTTP 受限 vs 服务器断连）
      final ProxyNode? probeNode = (matchedNodeId != null
              ? realList.where((n) => n.id == matchedNodeId).firstOrNull
              : null) ??
          state.activeNode;
      if (probeNode != null && !probeNode.server.endsWith('.example.com')) {
        final tcpMs = await _tcpPingNode(probeNode);
        if (!state.connected) return -1;
        if (tcpMs > 0) {
          _consecutiveLiveLatencyFailures = 0;
          state = state.copyWith(
            liveLatencyMs: tcpMs,
            liveLatencyTcpOnly: true,
            liveLatencyProbing: false,
            liveLatencyHistory: appendHistory(state.liveLatencyHistory, tcpMs),
            autoSelectedOutboundTag: syncedAutoTag,
          );
          return tcpMs;
        }
      }

      _consecutiveLiveLatencyFailures++;
      final nextHist = appendHistory(state.liveLatencyHistory, -2);
      if (force || _consecutiveLiveLatencyFailures >= 2 || state.liveLatencyMs <= 0) {
        state = state.copyWith(
          liveLatencyMs: -2,
          liveLatencyTcpOnly: false,
          liveLatencyProbing: false,
          liveLatencyHistory: nextHist,
          autoSelectedOutboundTag: syncedAutoTag,
        );
        return -2;
      }
      state = state.copyWith(
        liveLatencyProbing: false,
        liveLatencyHistory: nextHist,
        autoSelectedOutboundTag: syncedAutoTag ?? state.autoSelectedOutboundTag,
      );
      return state.liveLatencyMs;
    } finally {
      _refreshingLiveLatency = false;
      if (state.liveLatencyProbing) {
        state = state.copyWith(liveLatencyProbing: false);
      }
    }
  }

  /// 完全退出程序前安全停止内核并清理系统代理
  Future<void> shutdownForExit() async {
    _stopTelemetryLoop();
    await _engine.stop();
  }

  void updatePerAppProxyMode(PerAppProxyMode mode) {
    state = state.copyWith(perAppProxyMode: mode);
    unawaited(_persistState());
  }

  Future<String> updatePreferIpv4Only(bool enabled) async {
    state = state.copyWith(preferIpv4Only: enabled);
    await _persistState();
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return enabled
        ? '已开启仅 IPv4 出口防风控，已避开机场脏 IPv6 出口'
        : '已允许 IPv4/IPv6 双栈解析与路由';
  }

  Future<String> updateBlockAds(bool enabled) async {
    state = state.copyWith(blockAdsEnabled: enabled);
    await _persistState();
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return enabled
        ? '已开启广告拦截 (geosite-ads)，如遇部分网页异常可随时关闭'
        : '已关闭广告拦截，避免误杀测速站与 AI 服务回调域名';
  }

  Future<String> addCustomRule({
    required String matchType,
    required String pattern,
    required String action,
    String? targetOutboundId,
    String? targetOutboundName,
  }) async {
    final parts = pattern
        .split(RegExp(r'[,;\r\n]+'))
        .map((e) => SingBoxConfigCompiler.normalizeRulePattern(matchType, e))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '匹配规则内容不能为空';

    final existingKeys = state.customRules.map((r) => '${r.matchType}|${r.pattern}').toSet();
    final baseTs = DateTime.now().millisecondsSinceEpoch;
    final List<CustomRoutingRule> newRules = [];
    int idx = 0;
    for (final p in parts) {
      final key = '$matchType|$p';
      if (existingKeys.add(key)) {
        newRules.add(
          CustomRoutingRule(
            id: 'rule_${baseTs}_${idx++}',
            matchType: matchType,
            pattern: p,
            action: action,
            targetOutboundId: action == 'proxy' ? targetOutboundId : null,
            targetOutboundName: action == 'proxy' ? targetOutboundName : null,
          ),
        );
      }
    }
    if (newRules.isEmpty) return '所填规则已存在，无需重复添加';

    state = state.copyWith(customRules: [...newRules, ...state.customRules]);
    await _persistState();
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return newRules.length == 1
        ? '已添加自定义规则：${newRules.first.pattern}'
        : '已批量添加 ${newRules.length} 条自定义规则';
  }

  Future<String> deleteCustomRule(String ruleId) async {
    state = state.copyWith(
      customRules: state.customRules.where((r) => r.id != ruleId).toList(),
    );
    await _persistState();
    if (state.connected) {
      await toggleConnection();
      await toggleConnection();
    }
    return '已删除自定义分流规则';
  }

  void updateAutoCheckUpdate(bool enabled) {
    state = state.copyWith(autoCheckUpdate: enabled);
    _persistState();
  }

  void updateShowTraySpeed(bool enabled) {
    state = state.copyWith(showTraySpeed: enabled);
    unawaited(_persistState());
    _pushDesktopTrayState(force: true);
  }

  void skipUpdateVersion(String version) {
    state = state.copyWith(skippedUpdateVersion: version);
    _persistState();
  }

  Future<UpdateCheckResult> checkForUpdates({bool silent = false}) async {
    if (state.checkingUpdate) {
      return state.availableUpdate ??
          const UpdateCheckResult(
            hasUpdate: false,
            currentVersion: AppVersionInfo.currentVersion,
            platformKey: 'unknown',
          );
    }
    state = state.copyWith(checkingUpdate: true);
    try {
      final result = await AppUpdater.checkForUpdate(
        localProxyPort: state.connected ? state.mixedPort : null,
      );
      state = state.copyWith(
        checkingUpdate: false,
        availableUpdate: result.hasUpdate ? result : null,
        clearAvailableUpdate: !result.hasUpdate && result.error == null,
      );
      return result;
    } catch (e) {
      state = state.copyWith(checkingUpdate: false);
      return UpdateCheckResult(
        hasUpdate: false,
        currentVersion: AppVersionInfo.currentVersion,
        platformKey: 'unknown',
        error: e.toString(),
      );
    }
  }

  String previewCompiledSingBoxJson() {
    return SingBoxConfigCompiler.compileJsonString(
      nodes: state.nodes,
      selectedNodeId: state.selectedNodeId,
      options: _currentCompilerOptions(),
      chains: state.chains,
    );
  }
}
