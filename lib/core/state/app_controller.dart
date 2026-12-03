import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../clash_api/clash_api_client.dart';
import '../config_compiler/singbox_config_compiler.dart';
import '../engine/core_engine_bridge.dart';
import '../models/proxy_models.dart';
import '../parser/unified_profile_parser.dart';
import '../storage/app_file_helper.dart';

/// 全局应用不可变状态快照
class ProxyAppState {
  final AppSkin skin;
  final ProductEdition edition;
  final bool connected;
  final bool connecting;
  final bool runningRealCore;
  final int uptimeSeconds;
  final InboundMode inboundMode;
  final RoutingMode routingMode;
  final PerAppProxyMode perAppProxyMode;
  final bool fakeIpEnabled;
  final bool autoKillSwitchProtection;
  final bool allowLan;
  final int mixedPort;
  final String selectedGroup;
  final String? selectedNodeId;
  final bool testingLatency;
  final bool sortByLatency;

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
  final String? statusBannerMessage;

  const ProxyAppState({
    this.skin = AppSkin.aurora,
    this.edition = ProductEdition.v1Standalone,
    this.connected = false,
    this.connecting = false,
    this.runningRealCore = false,
    this.uptimeSeconds = 0,
    // 桌面端默认开启免管理员开箱即用的系统代理模式，移动端为系统 VPN (TUN)
    this.inboundMode = InboundMode.systemProxy,
    this.routingMode = RoutingMode.rule,
    this.perAppProxyMode = PerAppProxyMode.bypassCn,
    this.fakeIpEnabled = true,
    this.autoKillSwitchProtection = true,
    this.allowLan = false,
    this.mixedPort = 7890,
    this.selectedGroup = 'auto',
    this.selectedNodeId,
    this.testingLatency = false,
    this.sortByLatency = false,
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
    this.statusBannerMessage,
  });

  ProxyNode? get activeNode {
    if (nodes.isEmpty) return null;
    return nodes.firstWhere(
      (n) => n.id == selectedNodeId,
      orElse: () => nodes.first,
    );
  }

  double get sessionTotalGB => (sessionDownBytes + sessionUpBytes) / (1024 * 1024 * 1024);

  ProxyAppState copyWith({
    AppSkin? skin,
    ProductEdition? edition,
    bool? connected,
    bool? connecting,
    bool? runningRealCore,
    int? uptimeSeconds,
    InboundMode? inboundMode,
    RoutingMode? routingMode,
    PerAppProxyMode? perAppProxyMode,
    bool? fakeIpEnabled,
    bool? autoKillSwitchProtection,
    bool? allowLan,
    int? mixedPort,
    String? selectedGroup,
    String? selectedNodeId,
    bool? testingLatency,
    bool? sortByLatency,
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
    String? statusBannerMessage,
  }) {
    return ProxyAppState(
      skin: skin ?? this.skin,
      edition: edition ?? this.edition,
      connected: connected ?? this.connected,
      connecting: connecting ?? this.connecting,
      runningRealCore: runningRealCore ?? this.runningRealCore,
      uptimeSeconds: uptimeSeconds ?? this.uptimeSeconds,
      inboundMode: inboundMode ?? this.inboundMode,
      routingMode: routingMode ?? this.routingMode,
      perAppProxyMode: perAppProxyMode ?? this.perAppProxyMode,
      fakeIpEnabled: fakeIpEnabled ?? this.fakeIpEnabled,
      autoKillSwitchProtection: autoKillSwitchProtection ?? this.autoKillSwitchProtection,
      allowLan: allowLan ?? this.allowLan,
      mixedPort: mixedPort ?? this.mixedPort,
      selectedGroup: selectedGroup ?? this.selectedGroup,
      selectedNodeId: selectedNodeId ?? this.selectedNodeId,
      testingLatency: testingLatency ?? this.testingLatency,
      sortByLatency: sortByLatency ?? this.sortByLatency,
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
      statusBannerMessage: statusBannerMessage,
    );
  }
}

final appControllerProvider = NotifierProvider<AppController, ProxyAppState>(AppController.new);

class AppController extends Notifier<ProxyAppState> {
  final CoreEngineBridge _engine = CoreEngineBridge();
  final ClashApiClient _clashApi = const ClashApiClient();
  final Random _rng = Random();

  Timer? _telemetryTimer;
  StreamSubscription<({int upBytesPerSec, int downBytesPerSec})>? _wsTrafficSub;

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

  Future<void> _loadPersistedOrSeedState() async {
    try {
      final map = await AppFileHelper.readPersistedState();
      if (map == null) return;
      final skinStr = map['skin'] as String?;
      final savedNodesRaw = map['saved_nodes'] as List<dynamic>?;
      final savedProfilesRaw = map['saved_profiles'] as List<dynamic>?;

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
        // 确保归属关联合法有效
        if (loadedProfiles != null && loadedProfiles.isNotEmpty) {
          final validProfIds = loadedProfiles.map((p) => p.id).toSet();
          final fallbackProfId = loadedProfiles.first.id;
          final Map<String, ProxyNode> uniqueByEndpoint = {};
          for (final n in loadedNodes) {
            final normalized = validProfIds.contains(n.profileId) ? n : n.copyWith(profileId: fallbackProfId);
            uniqueByEndpoint.putIfAbsent('${normalized.name}|${normalized.server}|${normalized.serverPort}', () => normalized);
          }
          loadedNodes = uniqueByEndpoint.values.toList();
        }

        state = state.copyWith(
          skin: skin,
          nodes: loadedNodes,
          profiles: (loadedProfiles != null && loadedProfiles.isNotEmpty) ? loadedProfiles : state.profiles,
          selectedNodeId: loadedNodes.first.id,
        );
        await _persistState();
      } else if (skin != null) {
        state = state.copyWith(skin: skin);
      }
    } catch (_) {}
  }

  Future<void> _persistState() async {
    await AppFileHelper.writePersistedState({
      'skin': state.skin.name,
      'saved_nodes': state.nodes.map((n) => n.toJson()).toList(),
      'saved_profiles': state.profiles.map((p) => p.toJson()).toList(),
    });
  }

  void setSkin(AppSkin skin) {
    state = state.copyWith(skin: skin);
    _persistState();
  }

  void setEdition(ProductEdition edition) {
    state = state.copyWith(edition: edition);
  }

  CompilerOptions _currentCompilerOptions() {
    final isMobile = Platform.isAndroid || Platform.isIOS;
    return CompilerOptions(
      inboundMode: state.inboundMode,
      routingMode: state.routingMode,
      fakeIpEnabled: state.fakeIpEnabled,
      allowLan: state.allowLan,
      mixedPort: state.mixedPort,
      isMobilePlatform: isMobile,
      iosLowMemoryMode: Platform.isIOS,
      perAppProxyMode: state.perAppProxyMode,
      customRules: state.customRules,
      localRulesDir: CoreEngineBridge.locateLocalRulesDir(),
    );
  }

  /// 一键开启 / 断开代理连接
  Future<String> toggleConnection() async {
    if (state.connecting) return '正在切换连接状态...';

    if (state.connected) {
      state = state.copyWith(connecting: true);
      await _engine.stop();
      _stopTelemetryLoop();
      state = state.copyWith(
        connected: false,
        connecting: false,
        runningRealCore: false,
        downSpeedKB: 0,
        upSpeedKB: 0,
        statusBannerMessage: '已安全断开代理并还原系统网络',
      );
      return '已安全断开代理并还原系统网络';
    }

    final realNodes = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
    if (realNodes.isEmpty) {
      return '请先点击左下角「导入订阅 / 扫码识图」添加真实节点后再开启连接';
    }

    state = state.copyWith(connecting: true);
    final compiledJson = SingBoxConfigCompiler.compileJsonString(
      nodes: realNodes,
      selectedNodeId: state.selectedNodeId,
      options: _currentCompilerOptions(),
    );

    final res = await _engine.start(
      compiledSingBoxJson: compiledJson,
      inboundMode: state.inboundMode,
      mixedPort: state.mixedPort,
      perAppMode: state.perAppProxyMode,
    );

    if (!res.success) {
      state = state.copyWith(
        connected: false,
        connecting: false,
        runningRealCore: false,
        statusBannerMessage: res.message,
      );
      return res.message;
    }

    state = state.copyWith(
      connected: true,
      connecting: false,
      runningRealCore: res.runningRealCore,
      uptimeSeconds: 0,
      statusBannerMessage: res.message,
    );
    _startTelemetryLoop(useRealClashWs: res.runningRealCore);
    return res.message;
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
        if (state.uptimeSeconds % 2 == 0) {
          final liveConns = await _clashApi.fetchActiveConnections();
          state = state.copyWith(connections: liveConns);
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
    final updatedNodes = state.nodes.map((n) {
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
  }

  void _stopTelemetryLoop() {
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
    _wsTrafficSub?.cancel();
    _wsTrafficSub = null;
  }

  Future<void> setRoutingMode(RoutingMode mode) async {
    state = state.copyWith(routingMode: mode);
    if (state.connected && state.runningRealCore) {
      await _clashApi.updateRoutingMode(mode);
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
      return msg;
    }
    return '已切换为 ${mode.label}';
  }

  void setSelectedGroup(String group) {
    state = state.copyWith(selectedGroup: group);
    if (group == 'auto' && state.connected && state.runningRealCore) {
      _clashApi.selectOutbound(groupTag: 'PROXY', outboundTag: 'AUTO-BEST');
    }
  }

  Future<void> selectNode(String nodeId) async {
    state = state.copyWith(selectedNodeId: nodeId, selectedGroup: 'manual');
    if (state.connected && state.runningRealCore) {
      final realNodes = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
      final tagMap = SingBoxConfigCompiler.buildUniqueTagMap(realNodes);
      final targetTag = tagMap[nodeId];
      if (targetTag != null) {
        await _clashApi.selectOutbound(groupTag: 'PROXY', outboundTag: targetTag);
      }
    }
  }

  void toggleSortByLatency() {
    state = state.copyWith(sortByLatency: !state.sortByLatency);
  }

  /// 并发执行全节点真连接 URL-Test 测速
  Future<void> runUrlLatencyTests() async {
    if (state.testingLatency) return;
    state = state.copyWith(testingLatency: true);

    final realNodes = state.nodes.where((n) => !n.server.endsWith('.example.com')).toList();
    final tagMap = SingBoxConfigCompiler.buildUniqueTagMap(realNodes);

    final updated = await Future.wait(state.nodes.map((node) async {
      if (node.server.endsWith('.example.com')) return node;

      if (state.connected && state.runningRealCore) {
        final tag = tagMap[node.id];
        if (tag != null) {
          final delay = await _clashApi.testNodeUrlDelay(tag);
          return node.copyWith(latencyMs: delay);
        }
      }

      final sw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(
          node.server,
          node.serverPort,
          timeout: const Duration(milliseconds: 2800),
        );
        sw.stop();
        await socket.close();
        return node.copyWith(latencyMs: sw.elapsedMilliseconds);
      } catch (_) {
        return node.copyWith(latencyMs: -1);
      }
    }));

    state = state.copyWith(nodes: updated, testingLatency: false);
    _persistState();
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

        final otherRealNodes = state.nodes
            .where((n) => n.profileId != profileId && !n.server.endsWith('.example.com'))
            .toList();

        final mergedNodes = [...supportedNodes, ...otherRealNodes];
        state = state.copyWith(
          profiles: [newProfile, ...otherProfiles],
          nodes: mergedNodes,
          selectedNodeId: supportedNodes.first.id,
        );
        await _persistState();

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
    return '已保存自建节点「${node.name}」(${node.protocolBadge})';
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
  }

  void updateAutoKillSwitch(bool enabled) {
    state = state.copyWith(autoKillSwitchProtection: enabled);
  }

  void updateAllowLan(bool enabled) {
    state = state.copyWith(allowLan: enabled);
  }

  void updatePerAppProxyMode(PerAppProxyMode mode) {
    state = state.copyWith(perAppProxyMode: mode);
  }

  String previewCompiledSingBoxJson() {
    return SingBoxConfigCompiler.compileJsonString(
      nodes: state.nodes,
      selectedNodeId: state.selectedNodeId,
      options: _currentCompilerOptions(),
    );
  }
}
