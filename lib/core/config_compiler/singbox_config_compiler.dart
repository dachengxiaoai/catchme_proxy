import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/proxy_models.dart';

/// 编译选项：控制桌面端/移动端差异化参数、离线规则集目录与 DNS 防泄漏策略
class CompilerOptions {
  final InboundMode inboundMode;
  final RoutingMode routingMode;
  final bool fakeIpEnabled;
  final bool preferIpv4Only;
  final bool allowLan;
  final bool blockAdsEnabled;
  final int mixedPort;
  final int clashApiPort;
  final String clashApiSecret;
  final bool isMobilePlatform;
  final bool isAndroidPlatform;
  final bool isMacOsPlatform;
  final bool iosLowMemoryMode;
  final PerAppProxyMode perAppProxyMode;
  final List<String> bypassedWindowsProcesses;
  final List<CustomRoutingRule> customRules;
  final String? localRulesDir;
  final bool autoSelectLowestLatency;
  final bool autoSelectAllLines;
  final List<String> autoSelectLineIds;

  const CompilerOptions({
    this.inboundMode = InboundMode.systemProxy,
    this.routingMode = RoutingMode.rule,
    this.fakeIpEnabled = true,
    this.preferIpv4Only = true,
    this.allowLan = false,
    this.blockAdsEnabled = false,
    this.mixedPort = 7890,
    this.clashApiPort = 19090,
    this.clashApiSecret = 'catchme-local-secret',
    this.isMobilePlatform = false,
    this.isAndroidPlatform = false,
    this.isMacOsPlatform = false,
    this.iosLowMemoryMode = false,
    this.perAppProxyMode = PerAppProxyMode.bypassCn,
    this.bypassedWindowsProcesses = const [
      'WeChat.exe',
      'Weixin.exe',
      'DingTalk.exe',
      'Feishu.exe',
      'BaiduNetdisk.exe',
    ],
    this.customRules = const [],
    this.localRulesDir,
    this.autoSelectLowestLatency = false,
    this.autoSelectAllLines = true,
    this.autoSelectLineIds = const [],
  });
}

/// 将统一的 ProxyNode 池与用户策略编译为标准 sing-box (1.12+) 可执行配置 JSON
class SingBoxConfigCompiler {
  static String compileJsonString({
    required List<ProxyNode> nodes,
    required String? selectedNodeId,
    required CompilerOptions options,
    List<ProxyChain> chains = const [],
  }) {
    final map = compileMap(
      nodes: nodes,
      selectedNodeId: selectedNodeId,
      options: options,
      chains: chains,
    );
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  /// 生成全局 100% 唯一且稳定的节点 Tag 映射表，彻底杜绝 duplicate outbound/endpoint tag
  static Map<String, String> buildUniqueTagMap(List<ProxyNode> nodes) {
    final Map<String, String> idToTag = {};
    final Set<String> usedTags = {'PROXY', 'AUTO-BEST', 'AUTO-LOWEST', 'DIRECT'};
    for (int i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      String candidate = n.name.trim().isEmpty ? 'Node-${i + 1}' : n.name.trim();
      if (usedTags.contains(candidate)) {
        int suffix = 2;
        while (usedTags.contains('$candidate #$suffix')) {
          suffix++;
        }
        candidate = '$candidate #$suffix';
      }
      usedTags.add(candidate);
      idToTag[n.id] = candidate;
    }
    return idToTag;
  }

  /// 链式代理 Tag 映射（以 ⛓ 前缀区分，保证与普通节点不冲突）
  static Map<String, String> buildChainTagMap(List<ProxyChain> chains) {
    final Map<String, String> m = {};
    final Set<String> used = {};
    for (final c in chains) {
      final base = '⛓ ${c.name.trim().isEmpty ? '链式代理' : c.name.trim()}';
      String tag = base;
      int s = 2;
      while (used.contains(tag)) {
        tag = '$base #$s';
        s++;
      }
      used.add(tag);
      m[c.id] = tag;
    }
    return m;
  }

  static Map<String, dynamic> compileMap({
    required List<ProxyNode> nodes,
    required String? selectedNodeId,
    required CompilerOptions options,
    List<ProxyChain> chains = const [],
  }) {
    // 过滤 sing-box 不支持的旧式 mKCP 节点以及演示用 .example.com 假节点（当存在真实节点时）
    final supportedNodes = nodes.where((n) => n.transportType.toLowerCase() != 'kcp').toList();
    final realOnly = supportedNodes.where((n) => !n.server.endsWith('.example.com')).toList();
    final effectiveNodes = realOnly.isNotEmpty
        ? realOnly
        : (supportedNodes.isNotEmpty ? supportedNodes : [_fallbackDirectPlaceholder()]);

    final tagMap = buildUniqueTagMap(effectiveNodes);
    final nodeTags = effectiveNodes.map((n) => tagMap[n.id]!).toList();

    // 编译链式代理：克隆落地节点为独立 outbound，并通过 detour 指向前置节点
    final chainTagMap = buildChainTagMap(chains);
    final List<String> chainTags = [];
    final List<Map<String, dynamic>> chainOutbounds = [];
    final List<Map<String, dynamic>> chainEndpoints = [];
    for (final c in chains) {
      final landing = ProxyChain.resolveNode(effectiveNodes, c.landingNodeId, c.landingKey);
      if (landing == null) continue;
      String? frontTag;
      if (c.frontNodeId == ProxyChain.autoBestId) {
        frontTag = 'AUTO-BEST';
      } else {
        final front = ProxyChain.resolveNode(effectiveNodes, c.frontNodeId, c.frontKey);
        if (front == null || front.id == landing.id) continue;
        frontTag = tagMap[front.id];
      }
      if (frontTag == null) continue;
      final tag = chainTagMap[c.id]!;
      if (landing.protocol == ProxyProtocol.wireguard) {
        chainEndpoints.add(_compileWireGuardEndpoint(landing, tag)..['detour'] = frontTag);
      } else {
        chainOutbounds.add(_compileSingleOutbound(landing, tag)..['detour'] = frontTag);
      }
      chainTags.add(tag);
    }

    final selectedNode = effectiveNodes.where((n) => n.id == selectedNodeId).firstOrNull;
    final selectedChainTag = selectedNodeId == null ? null : chainTagMap[selectedNodeId];
    final String manualOrFallbackTarget = (selectedChainTag != null && chainTags.contains(selectedChainTag))
        ? selectedChainTag
        : (selectedNode != null ? tagMap[selectedNode.id]! : 'AUTO-LOWEST');
    final String defaultProxyTarget =
        options.autoSelectLowestLatency ? 'AUTO-LOWEST' : manualOrFallbackTarget;

    // 构建自动最低延迟候选列表：默认包含全部真实节点与链式代理；自定义时仅包含用户勾选线路
    final Set<String> allAvailablePool = {...nodeTags, ...chainTags};
    final List<String> autoLowestTags = [];
    if (options.autoSelectAllLines) {
      autoLowestTags.addAll(nodeTags);
      autoLowestTags.addAll(chainTags);
    } else {
      final Set<String> seenTags = {};
      for (final id in options.autoSelectLineIds) {
        final mappedTag = tagMap[id] ?? chainTagMap[id];
        if (mappedTag != null && allAvailablePool.contains(mappedTag) && seenTags.add(mappedTag)) {
          autoLowestTags.add(mappedTag);
        }
      }
      if (autoLowestTags.isEmpty) {
        autoLowestTags.addAll(nodeTags);
        autoLowestTags.addAll(chainTags);
      }
    }

    final wgNodes = effectiveNodes.where((n) => n.protocol == ProxyProtocol.wireguard).toList();
    final nonWgNodes = effectiveNodes.where((n) => n.protocol != ProxyProtocol.wireguard).toList();

    return {
      'log': {
        'level': 'warn',
        'timestamp': true,
      },
      'dns': _buildDnsSection(options),
      'inbounds': _buildInbounds(options),
      if (wgNodes.isNotEmpty || chainEndpoints.isNotEmpty)
        'endpoints': [
          ...wgNodes.map((n) => _compileWireGuardEndpoint(n, tagMap[n.id]!)),
          ...chainEndpoints,
        ],
      'outbounds': [
        {
          'type': 'selector',
          'tag': 'PROXY',
          'outbounds': ['AUTO-LOWEST', 'AUTO-BEST', ...chainTags, ...nodeTags, 'DIRECT'],
          'default': defaultProxyTarget,
          'interrupt_exist_connections': true,
        },
        {
          'type': 'urltest',
          'tag': 'AUTO-LOWEST',
          'outbounds': autoLowestTags,
          // 使用非 Google 的 Apple Captive 轻量端点，避免后台定时测速高频请求 Google 域名触发风控
          'url': 'http://captive.apple.com/hotspot-detect.html',
          'interval': '5m',
          'tolerance': 80,
          'idle_timeout': '30m',
          'interrupt_exist_connections': false,
        },
        {
          'type': 'urltest',
          'tag': 'AUTO-BEST',
          'outbounds': nodeTags,
          // 使用非 Cloudflare / 非 Google 的 Apple Captive 端点，兼容 Workers 节点且不消耗 Google IP 信誉
          'url': 'http://captive.apple.com/hotspot-detect.html',
          'interval': '10m',
          'tolerance': 50,
          'idle_timeout': '30m',
        },
        ...nonWgNodes.map((n) => _compileSingleOutbound(n, tagMap[n.id]!)),
        ...chainOutbounds,
        {'type': 'direct', 'tag': 'DIRECT'},
      ],
      'route': _buildRouteSection(
        options,
        outboundIdToTag: {...tagMap, ...chainTagMap},
        validOutbounds: allAvailablePool,
      ),
      'experimental': {
        'cache_file': {
          'enabled': true,
          'store_fakeip': options.fakeIpEnabled,
          'store_rdrc': true,
        },
        'clash_api': {
          'external_controller': '127.0.0.1:${options.clashApiPort}',
          'secret': options.clashApiSecret,
          'default_mode': options.routingMode.name,
        },
      },
    };
  }

  /// 规范化自定义规则匹配文本（域名类自动去除协议、路径、端口与前导通配符/点号并转小写）
  static String normalizeRulePattern(String matchType, String rawPattern) {
    var value = rawPattern.trim();
    if (value.isEmpty) return '';
    if (matchType == 'domain_suffix' ||
        matchType == 'domain_keyword' ||
        matchType == 'domain') {
      value = value.toLowerCase();
      if (value.startsWith('http://') || value.startsWith('https://')) {
        final uri = Uri.tryParse(value);
        if (uri != null && uri.host.isNotEmpty) {
          value = uri.host.toLowerCase();
        } else {
          value = value.replaceFirst(RegExp(r'^https?://'), '');
          value = value.split('/').first.split('?').first.split('#').first;
          value = value.split(':').first;
        }
      } else if (matchType != 'domain_keyword') {
        if (value.contains('/')) {
          value = value.split('/').first;
        }
        if (value.contains('?')) {
          value = value.split('?').first;
        }
        if (value.contains(':')) {
          value = value.split(':').first;
        }
      }
      while (value.startsWith('*.')) {
        value = value.substring(2);
      }
      while (value.startsWith('.')) {
        value = value.substring(1);
      }
      value = value.trim();
    }
    return value;
  }

  static Map<String, dynamic> _buildDnsSection(CompilerOptions options) {
    // Android 上由 hev-socks5-tunnel 的 mapdns 在 TUN 层做 Fake-IP 映射，sing-box 内部不再重复启用 fakeip
    final bool useFakeIp = options.fakeIpEnabled && !options.isAndroidPlatform;
    final List<Map<String, dynamic>> customDnsRules = [];
    for (final cr in options.customRules) {
      if (cr.matchType != 'domain_suffix' &&
          cr.matchType != 'domain_keyword' &&
          cr.matchType != 'domain') {
        continue;
      }
      final normalized = normalizeRulePattern(cr.matchType, cr.pattern);
      if (normalized.isEmpty) continue;
      if (cr.action == 'block') {
        customDnsRules.add({
          cr.matchType: [normalized],
          'action': 'reject',
        });
      } else if (cr.action == 'direct') {
        customDnsRules.add({
          cr.matchType: [normalized],
          'server': 'dns-direct',
        });
      } else {
        if (useFakeIp) {
          customDnsRules.add({
            cr.matchType: [normalized],
            'query_type': options.preferIpv4Only ? ['A'] : ['A', 'AAAA'],
            'server': 'dns-fakeip',
            'rewrite_ttl': 1,
          });
        }
        customDnsRules.add({
          cr.matchType: [normalized],
          'server': 'dns-remote',
        });
      }
    }
    return {
      'servers': [
        {
          // 使用 Google 8.8.8.8 DoH 避免 Cloudflare Workers 节点禁止访问 1.1.1.1 的回环限制
          'type': 'https',
          'tag': 'dns-remote',
          'server': '8.8.8.8',
          'detour': 'PROXY',
        },
        {
          'type': 'udp',
          'tag': 'dns-direct',
          'server': '223.5.5.5',
        },
        if (useFakeIp)
          {
            'type': 'fakeip',
            'tag': 'dns-fakeip',
            'inet4_range': '198.18.0.0/15',
            if (!options.preferIpv4Only) 'inet6_range': 'fc00::/18',
          },
      ],
      'rules': [
        ...customDnsRules,
        {
          'clash_mode': 'direct',
          'server': 'dns-direct',
        },
        {
          'clash_mode': 'global',
          'server': useFakeIp ? 'dns-fakeip' : 'dns-remote',
        },
        if (options.blockAdsEnabled)
          {
            'rule_set': 'geosite-ads',
            'action': 'reject',
          },
        {
          'domain_suffix': ['cn'],
          'server': 'dns-direct',
        },
        {
          'rule_set': 'geosite-cn',
          'server': 'dns-direct',
        },
        // Fake-IP 跳过白名单：测速站点、系统连通性检测与 NTP 直连返回真实 IP，避免与直连节点分裂
        if (useFakeIp)
          {
            'domain_suffix': [
              'speedtest.cn',
              'ooklaserver.net',
              'speedtest.net',
              'captive.apple.com',
              'time.apple.com',
              'time.windows.com',
              'pool.ntp.org',
              'msftconnecttest.com',
              'msftncsi.com',
              'local',
              'localhost',
              'lan',
              'home.arpa',
            ],
            'server': 'dns-direct',
          },
        if (useFakeIp)
          {
            'query_type': options.preferIpv4Only ? ['A'] : ['A', 'AAAA'],
            'server': 'dns-fakeip',
            'rewrite_ttl': 1,
          },
      ],
      'final': 'dns-remote',
      'strategy': options.preferIpv4Only ? 'ipv4_only' : 'prefer_ipv4',
      'independent_cache': true,
    };
  }

  static List<Map<String, dynamic>> _buildInbounds(CompilerOptions options) {
    final listenAddr = options.allowLan ? '0.0.0.0' : '127.0.0.1';
    final List<Map<String, dynamic>> list = [
      {
        'type': 'mixed',
        'tag': 'mixed-in',
        'listen': listenAddr,
        'listen_port': options.mixedPort,
        'set_system_proxy': !options.isMobilePlatform && options.inboundMode == InboundMode.systemProxy,
      },
    ];

    // Android 使用 VpnService + hev-socks5-tunnel 接管 TUN，sing-box 仅开放 mixed-in 端口
    if (!options.isAndroidPlatform && (options.inboundMode == InboundMode.tun || options.isMobilePlatform)) {
      list.insert(0, {
        'type': 'tun',
        'tag': 'tun-in',
        // macOS/Darwin 必须由内核自动分配 utunX，不可传自定义 CatchMeTun 名称
        if (!options.isMacOsPlatform) 'interface_name': options.isMobilePlatform ? 'tun0' : 'CatchMeTun',
        'address': [
          '172.19.0.1/30',
          if (!options.iosLowMemoryMode && !options.isMacOsPlatform && !options.preferIpv4Only)
            'fdfe:dcba:9876::1/126',
        ],
        'mtu': options.iosLowMemoryMode ? 1400 : 1500,
        'auto_route': true,
        'strict_route': !options.isMacOsPlatform,
        'stack': options.iosLowMemoryMode ? 'gvisor' : 'mixed',
      });
    }

    return list;
  }

  static const List<String> _privateIpCidrs = [
    '10.0.0.0/8',
    '127.0.0.0/8',
    '169.254.0.0/16',
    '172.16.0.0/12',
    '192.168.0.0/16',
    '::1/128',
    'fe80::/10',
  ];

  static Map<String, dynamic> _buildRouteSection(
    CompilerOptions options, {
    Map<String, String> outboundIdToTag = const {},
    Set<String> validOutbounds = const {},
  }) {
    const String finalOutbound = 'PROXY';

    final List<Map<String, dynamic>> rules = [
      {'action': 'sniff'},
      {'protocol': 'dns', 'action': 'hijack-dns'},
      {'port': 53, 'action': 'hijack-dns'},
      // 使用显式内网网段替代 ip_is_private，避免 Fake-IP (198.18.0.0/15, fc00::/18) 被误判为私网走 DIRECT
      {
        'ip_cidr': _privateIpCidrs,
        'outbound': 'DIRECT',
      },
    ];

    // 用户自定义规则优先级高于 clash_mode (global/direct)，确保显式直连白名单/拦截/指定出口始终生效
    for (final cr in options.customRules) {
      final normalized = normalizeRulePattern(cr.matchType, cr.pattern);
      if (normalized.isEmpty) continue;
      if (cr.action == 'block') {
        rules.add({
          cr.matchType: [normalized],
          'action': 'reject',
        });
      } else if (cr.action == 'direct') {
        rules.add({
          cr.matchType: [normalized],
          'outbound': 'DIRECT',
        });
      } else {
        final idTag =
            (cr.targetOutboundId != null && cr.targetOutboundId!.isNotEmpty)
                ? outboundIdToTag[cr.targetOutboundId!]
                : null;
        final nameTag = cr.targetOutboundName?.trim();
        final resolvedOutbound =
            (idTag != null && validOutbounds.contains(idTag))
                ? idTag
                : (nameTag != null &&
                        nameTag.isNotEmpty &&
                        validOutbounds.contains(nameTag))
                    ? nameTag
                    : 'PROXY';
        rules.add({
          cr.matchType: [normalized],
          'outbound': resolvedOutbound,
        });
      }
    }

    rules.addAll([
      {'clash_mode': 'direct', 'outbound': 'DIRECT'},
      {'clash_mode': 'global', 'protocol': 'quic', 'action': 'reject'},
      {'clash_mode': 'global', 'outbound': 'PROXY'},
    ]);

    if (!options.isMobilePlatform &&
        options.perAppProxyMode == PerAppProxyMode.bypassCn &&
        options.bypassedWindowsProcesses.isNotEmpty) {
      rules.add({
        'process_name': options.bypassedWindowsProcesses,
        'outbound': 'DIRECT',
      });
    }

    // 始终编入 rule 模式的规则，确保从 direct / global 热切换回 rule 时无需重启内核即可立即生效
    rules.addAll([
      if (options.blockAdsEnabled) {'rule_set': 'geosite-ads', 'action': 'reject'},
      {
        'domain_suffix': ['speedtest.cn', 'ooklaserver.net'],
        'outbound': 'DIRECT',
      },
      // 对标 Shadowrocket / v2rayN：所有 .cn 顶级域名直接直连，避免企业/政务/小众站点未进 geosite-cn 时误走代理
      {
        'domain_suffix': ['cn'],
        'outbound': 'DIRECT',
      },
      {'rule_set': ['geosite-cn', 'geoip-cn'], 'outbound': 'DIRECT'},
      // 拦截海外/代理链路的 UDP QUIC，强制浏览器/下载器走更稳定的 TCP HTTP/2（显著提升 VMess/SOCKS5 吞吐）
      {'protocol': 'quic', 'action': 'reject'},
    ]);

    return {
      'auto_detect_interface': !options.isAndroidPlatform,
      'default_domain_resolver': 'dns-direct',
      'rules': rules,
      'rule_set': _buildRuleSetDefinitions(
        options.localRulesDir,
        includeAds: options.blockAdsEnabled,
      ),
      'final': finalOutbound,
    };
  }

  /// 优先加载本地内置离线 .srs 二进制规则集（0.1秒极速启动免联网下载死锁）
  static List<Map<String, dynamic>> _buildRuleSetDefinitions(
    String? localRulesDir, {
    bool includeAds = false,
  }) {
    if (localRulesDir != null) {
      final cnSite = p.join(localRulesDir, 'geosite-cn.srs');
      final cnIp = p.join(localRulesDir, 'geoip-cn.srs');
      final adsSite = p.join(localRulesDir, 'geosite-category-ads-all.srs');
      if (File(cnSite).existsSync() &&
          File(cnIp).existsSync() &&
          (!includeAds || File(adsSite).existsSync())) {
        return [
          {'tag': 'geosite-cn', 'type': 'local', 'format': 'binary', 'path': cnSite},
          {'tag': 'geoip-cn', 'type': 'local', 'format': 'binary', 'path': cnIp},
          if (includeAds)
            {'tag': 'geosite-ads', 'type': 'local', 'format': 'binary', 'path': adsSite},
        ];
      }
    }

    return [
      {
        'tag': 'geosite-cn',
        'type': 'remote',
        'format': 'binary',
        'url': 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-cn.srs',
        'download_detour': 'PROXY',
      },
      {
        'tag': 'geoip-cn',
        'type': 'remote',
        'format': 'binary',
        'url': 'https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-cn.srs',
        'download_detour': 'PROXY',
      },
      if (includeAds)
        {
          'tag': 'geosite-ads',
          'type': 'remote',
          'format': 'binary',
          'url': 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-category-ads-all.srs',
          'download_detour': 'PROXY',
        },
    ];
  }

  static Map<String, dynamic> _compileWireGuardEndpoint(ProxyNode n, String tag) {
    return {
      'type': 'wireguard',
      'tag': tag,
      'address': n.wgLocalAddress,
      'private_key': n.wgPrivateKey ?? '',
      'peers': [
        {
          'address': n.server,
          'port': n.serverPort,
          'public_key': n.wgPeerPublicKey ?? '',
          if (n.wgPreSharedKey != null && n.wgPreSharedKey!.isNotEmpty)
            'pre_shared_key': n.wgPreSharedKey,
          'allowed_ips': ['0.0.0.0/0', '::/0'],
          if (n.wgReserved != null) 'reserved': n.wgReserved,
        },
      ],
      'mtu': n.wgMtu,
    };
  }

  // sing-box 1.12.22 (Go 1.25) 底层已默认开启 TCP Keep-Alive，此处注入 connect_timeout 加快死连接故障切换
  static const Map<String, dynamic> _tcpDialFields = {
    'connect_timeout': '10s',
  };

  static Map<String, dynamic> _compileSingleOutbound(ProxyNode n, String tag) {
    if (n.rawSingBoxOutbound != null) {
      final cloned = Map<String, dynamic>.from(n.rawSingBoxOutbound!);
      cloned['tag'] = tag;
      return cloned;
    }

    // 关键兼容：WebSocket + TLS 在开启 uTLS 时必须显式指定 ALPN 为 http/1.1，防止协商为 h2 导致 WS Upgrade 失败
    final isWs = n.transportType.toLowerCase() == 'ws';
    final wsDefaultAlpn = isWs ? const ['http/1.1'] : const <String>[];

    switch (n.protocol) {
      case ProxyProtocol.vless:
        return {
          'type': 'vless',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          'uuid': n.uuid ?? '',
          if (n.flow != null && n.flow!.isNotEmpty) 'flow': n.flow,
          'packet_encoding': 'xudp',
          if (n.tlsEnabled) 'tls': _buildTlsObject(n, defaultAlpn: wsDefaultAlpn),
          if (_hasTransport(n)) 'transport': _buildTransportObject(n),
          if (n.detourTag != null) 'detour': n.detourTag,
          ..._tcpDialFields,
        };

      case ProxyProtocol.vmess:
        return {
          'type': 'vmess',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          'uuid': n.uuid ?? '',
          'security': n.method ?? 'auto',
          'alter_id': n.alterId,
          if (n.tlsEnabled) 'tls': _buildTlsObject(n, defaultAlpn: wsDefaultAlpn),
          if (_hasTransport(n)) 'transport': _buildTransportObject(n),
          ..._tcpDialFields,
        };

      case ProxyProtocol.hysteria2:
        return {
          'type': 'hysteria2',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          'password': n.password ?? '',
          if (n.upMbps != null) 'up_mbps': n.upMbps,
          if (n.downMbps != null) 'down_mbps': n.downMbps,
          if (n.obfsType != null && n.obfsType!.isNotEmpty)
            'obfs': {
              'type': n.obfsType,
              'password': n.obfsPassword ?? '',
            },
          'tls': _buildTlsObject(n, defaultAlpn: const ['h3']),
        };

      case ProxyProtocol.tuic:
        return {
          'type': 'tuic',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          'uuid': n.uuid ?? '',
          'password': n.password ?? '',
          'congestion_control': n.congestionControl ?? 'bbr',
          'udp_relay_mode': 'native',
          'tls': _buildTlsObject(n, defaultAlpn: const ['h3']),
        };

      case ProxyProtocol.trojan:
        return {
          'type': 'trojan',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          'password': n.password ?? '',
          'tls': _buildTlsObject(n, defaultAlpn: wsDefaultAlpn),
          if (_hasTransport(n)) 'transport': _buildTransportObject(n),
          ..._tcpDialFields,
        };

      case ProxyProtocol.shadowsocks:
        return {
          'type': 'shadowsocks',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          'method': n.method ?? '2022-blake3-aes-256-gcm',
          'password': n.password ?? '',
          ..._tcpDialFields,
        };

      case ProxyProtocol.anytls:
        return {
          'type': 'anytls',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          'password': n.password ?? '',
          'tls': _buildTlsObject(n),
          ..._tcpDialFields,
        };

      case ProxyProtocol.wireguard:
      case ProxyProtocol.socks:
      case ProxyProtocol.http:
      case ProxyProtocol.naive:
      case ProxyProtocol.ssh:
        final isHttp = n.protocol == ProxyProtocol.http;
        return {
          'type': isHttp ? 'http' : 'socks',
          'tag': tag,
          'server': n.server,
          'server_port': n.serverPort,
          if (!isHttp) ...{
            'version': '5',
            'network': 'tcp',
          },
          if (n.uuid != null && n.uuid!.isNotEmpty) 'username': n.uuid,
          if (n.password != null && n.password!.isNotEmpty) 'password': n.password,
          if (isHttp && n.tlsEnabled) 'tls': _buildTlsObject(n),
          ..._tcpDialFields,
        };
    }
  }

  static Map<String, dynamic> _buildTlsObject(
    ProxyNode n, {
    List<String> defaultAlpn = const [],
  }) {
    final alpnList = n.alpn.isNotEmpty ? n.alpn : defaultAlpn;
    return {
      'enabled': true,
      'server_name': n.sni ?? n.server,
      'insecure': n.insecure,
      if (alpnList.isNotEmpty) 'alpn': alpnList,
      if (n.utlsFingerprint != null && n.utlsFingerprint!.isNotEmpty)
        'utls': {
          'enabled': true,
          'fingerprint': n.utlsFingerprint,
        },
      if (n.realityEnabled)
        'reality': {
          'enabled': true,
          'public_key': n.realityPublicKey ?? '',
          if (n.realityShortId != null && n.realityShortId!.isNotEmpty)
            'short_id': n.realityShortId,
        },
    };
  }

  static bool _hasTransport(ProxyNode n) {
    final t = n.transportType.toLowerCase();
    return t == 'ws' || t == 'grpc' || t == 'http' || t == 'httpupgrade';
  }

  static Map<String, dynamic> _buildTransportObject(ProxyNode n) {
    final t = n.transportType.toLowerCase();
    switch (t) {
      case 'ws':
        // 自动拆分 Cloudflare Workers 常见的 /?ed=2048 Early Data 参数
        String cleanPath = n.wsPath ?? '/';
        int earlyData = 0;
        if (cleanPath.contains('?ed=')) {
          final parts = cleanPath.split('?ed=');
          cleanPath = parts[0].isEmpty ? '/' : parts[0];
          earlyData = int.tryParse(parts[1].split('&').first) ?? 0;
        }
        return {
          'type': 'ws',
          'path': cleanPath,
          if (n.wsHost != null && n.wsHost!.isNotEmpty)
            'headers': {'Host': n.wsHost},
          if (earlyData > 0) ...{
            'max_early_data': earlyData,
            'early_data_header_name': 'Sec-WebSocket-Protocol',
          },
        };
      case 'grpc':
        return {
          'type': 'grpc',
          'service_name': n.grpcServiceName ?? '',
        };
      case 'httpupgrade':
        return {
          'type': 'httpupgrade',
          'path': n.wsPath ?? '/',
          if (n.wsHost != null && n.wsHost!.isNotEmpty) 'host': n.wsHost,
        };
      default:
        return {'type': 'http'};
    }
  }

  static ProxyNode _fallbackDirectPlaceholder() => const ProxyNode(
        id: 'placeholder01',
        name: '默认直连兜底',
        regionCode: 'GL',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'DIRECT',
        server: '127.0.0.1',
        serverPort: 1080,
      );
}
