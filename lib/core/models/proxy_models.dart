import 'dart:convert';

/// 支持的全量代理协议枚举
enum ProxyProtocol {
  vless('VLESS'),
  vmess('VMess'),
  hysteria2('Hysteria 2'),
  tuic('TUIC v5'),
  trojan('Trojan'),
  shadowsocks('Shadowsocks'),
  wireguard('WireGuard'),
  anytls('AnyTLS'),
  naive('NaiveProxy'),
  ssh('SSH'),
  socks('SOCKS5'),
  http('HTTP(S)');

  final String displayName;
  const ProxyProtocol(this.displayName);
}

/// 路由分流策略（非全局智能分流 / 全局代理 / 全局直连）
enum RoutingMode {
  rule('智能规则分流', '国内直连 · 海外走代理'),
  global('全局代理模式', '所有公网流量经过代理节点'),
  direct('全局直连模式', '临时绕过全部代理节点');

  final String label;
  final String subtitle;
  const RoutingMode(this.label, this.subtitle);
}

/// 流量接管引擎（系统代理 / TUN 虚拟网卡模式）
enum InboundMode {
  systemProxy('系统代理模式', 'HTTP / SOCKS5 轻量挂载'),
  tun('TUN 虚拟网卡模式', '内核级全局接管 TCP / UDP 与游戏终端');

  final String label;
  final String subtitle;
  const InboundMode(this.label, this.subtitle);
}

/// 分应用代理模式（Android VpnService & 桌面进程级分流）
enum PerAppProxyMode {
  bypassCn('绕过国内常用应用 (推荐)'),
  onlySelected('仅代理已勾选的海外应用'),
  allApps('接管所有应用');

  final String label;
  const PerAppProxyMode(this.label);
}

/// 主题视觉皮肤（与 v2.0 旗舰原型完全一致的三套高定皮肤）
enum AppSkin {
  aurora('极光暗夜'),
  glacier('纯净冰川'),
  cyber('赛博霓虹');

  final String label;
  const AppSkin(this.label);
}

/// 产品运行版本形态（V1 纯工具客户端 vs V2 商业化面板融合端）
enum ProductEdition {
  v1Standalone,
  v2Commercial,
}

/// 用户界面复杂度模式（小白极简模式 vs 大佬专业模式）
enum UserExperienceMode {
  beginner('小白极简模式', '隐藏专业参数，一键智能加速'),
  expert('大佬专业模式', '完整路由、TUN、自定义规则与连接流');

  final String label;
  final String subtitle;
  const UserExperienceMode(this.label, this.subtitle);
}

/// 统一代理节点数据模型（兼容所有协议的核心参数与 sing-box Outbound 映射）
class ProxyNode {
  final String id;
  final String name;
  final String regionCode; // HK, TW, JP, SG, US, KR, UK, DE, OTHER
  final ProxyProtocol protocol;
  final String protocolBadge; // 例如 'VLESS · Reality', 'Hysteria 2', 'SS-2022'
  final String server;
  final int serverPort;

  // 认证字段
  final String? uuid;
  final String? password;
  final String? method; // Shadowsocks 加密方式 (包含 2022-blake3-aes-256-gcm 等)
  final int alterId;

  // TLS / Reality / 伪装相关
  final bool tlsEnabled;
  final String? sni;
  final bool insecure;
  final List<String> alpn;
  final String? utlsFingerprint; // chrome, firefox, safari, ios, randomized
  final String? flow; // xtls-rprx-vision
  final bool realityEnabled;
  final String? realityPublicKey;
  final String? realityShortId;

  // 传输层 (ws / grpc / httpupgrade / quic)
  final String transportType; // tcp, ws, grpc, http, httpupgrade, quic
  final String? wsPath;
  final String? wsHost;
  final String? grpcServiceName;

  // Hysteria2 / TUIC 专属参数
  final int? upMbps;
  final int? downMbps;
  final String? obfsType;
  final String? obfsPassword;
  final String? congestionControl; // bbr, cubic, new_reno

  // WireGuard 专属参数
  final String? wgPrivateKey;
  final String? wgPeerPublicKey;
  final String? wgPreSharedKey;
  final List<String> wgLocalAddress;
  final List<int>? wgReserved;
  final int wgMtu;

  // 链式代理前置/落地标识
  final String? detourTag;

  // 运行时测速、真实 IP 归属地与流量消耗遥测
  final int latencyMs; // -1 表示超时或未测速
  final double packetLossRate; // 0.0 ~ 100.0
  final int consumedBytes;
  final String multiplier; // 例如 '1.0x', '自建'
  final String profileId;
  final String? ipLocation; // 通过真实 IP 查出的中文归属地，如 '美国 · 圣何塞'
  final String? resolvedIp; // 域名解析后的真实 IPv4 地址

  // 原始扩展配置兜底（若来自完整 sing-box outbound JSON 可无损保留自定义字段）
  final Map<String, dynamic>? rawSingBoxOutbound;

  const ProxyNode({
    required this.id,
    required this.name,
    required this.regionCode,
    required this.protocol,
    required this.protocolBadge,
    required this.server,
    required this.serverPort,
    this.uuid,
    this.password,
    this.method,
    this.alterId = 0,
    this.tlsEnabled = false,
    this.sni,
    this.insecure = false,
    this.alpn = const [],
    this.utlsFingerprint,
    this.flow,
    this.realityEnabled = false,
    this.realityPublicKey,
    this.realityShortId,
    this.transportType = 'tcp',
    this.wsPath,
    this.wsHost,
    this.grpcServiceName,
    this.upMbps,
    this.downMbps,
    this.obfsType,
    this.obfsPassword,
    this.congestionControl,
    this.wgPrivateKey,
    this.wgPeerPublicKey,
    this.wgPreSharedKey,
    this.wgLocalAddress = const ['172.16.0.2/32'],
    this.wgReserved,
    this.wgMtu = 1408,
    this.detourTag,
    this.latencyMs = -1,
    this.packetLossRate = 0.0,
    this.consumedBytes = 0,
    this.multiplier = '1.0x',
    this.profileId = 'local',
    this.ipLocation,
    this.resolvedIp,
    this.rawSingBoxOutbound,
  });

  ProxyNode copyWith({
    String? id,
    String? name,
    String? regionCode,
    int? latencyMs,
    double? packetLossRate,
    int? consumedBytes,
    String? profileId,
    String? ipLocation,
    String? resolvedIp,
    bool clearGeo = false,
  }) {
    return ProxyNode(
      id: id ?? this.id,
      name: name ?? this.name,
      regionCode: regionCode ?? this.regionCode,
      protocol: protocol,
      protocolBadge: protocolBadge,
      server: server,
      serverPort: serverPort,
      uuid: uuid,
      password: password,
      method: method,
      alterId: alterId,
      tlsEnabled: tlsEnabled,
      sni: sni,
      insecure: insecure,
      alpn: alpn,
      utlsFingerprint: utlsFingerprint,
      flow: flow,
      realityEnabled: realityEnabled,
      realityPublicKey: realityPublicKey,
      realityShortId: realityShortId,
      transportType: transportType,
      wsPath: wsPath,
      wsHost: wsHost,
      grpcServiceName: grpcServiceName,
      upMbps: upMbps,
      downMbps: downMbps,
      obfsType: obfsType,
      obfsPassword: obfsPassword,
      congestionControl: congestionControl,
      wgPrivateKey: wgPrivateKey,
      wgPeerPublicKey: wgPeerPublicKey,
      wgPreSharedKey: wgPreSharedKey,
      wgLocalAddress: wgLocalAddress,
      wgReserved: wgReserved,
      wgMtu: wgMtu,
      detourTag: detourTag,
      latencyMs: latencyMs ?? this.latencyMs,
      packetLossRate: packetLossRate ?? this.packetLossRate,
      consumedBytes: consumedBytes ?? this.consumedBytes,
      multiplier: multiplier,
      profileId: profileId ?? this.profileId,
      ipLocation: clearGeo ? null : (ipLocation ?? this.ipLocation),
      resolvedIp: clearGeo ? null : (resolvedIp ?? this.resolvedIp),
      rawSingBoxOutbound: rawSingBoxOutbound,
    );
  }

  double get consumedMB => consumedBytes / (1024 * 1024);

  /// 节点所属国家/地区中文归属地名称（优先展示真实 IP 查询出的物理归属地）
  String get regionDisplayName {
    if (ipLocation != null && ipLocation!.trim().isNotEmpty) {
      return ipLocation!.trim();
    }
    return switch (regionCode.toUpperCase()) {
      'HK' => '中国香港',
      'TW' => '中国台湾',
      'JP' => '日本',
      'SG' => '新加坡',
      'US' => '美国',
      'KR' => '韩国',
      'UK' => '英国',
      'DE' => '德国',
      _ => '解析归属中...',
    };
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'regionCode': regionCode,
        'protocol': protocol.name,
        'protocolBadge': protocolBadge,
        'server': server,
        'serverPort': serverPort,
        'uuid': uuid,
        'password': password,
        'method': method,
        'alterId': alterId,
        'tlsEnabled': tlsEnabled,
        'sni': sni,
        'insecure': insecure,
        'alpn': alpn,
        'utlsFingerprint': utlsFingerprint,
        'flow': flow,
        'realityEnabled': realityEnabled,
        'realityPublicKey': realityPublicKey,
        'realityShortId': realityShortId,
        'transportType': transportType,
        'wsPath': wsPath,
        'wsHost': wsHost,
        'grpcServiceName': grpcServiceName,
        'upMbps': upMbps,
        'downMbps': downMbps,
        'obfsType': obfsType,
        'obfsPassword': obfsPassword,
        'congestionControl': congestionControl,
        'wgPrivateKey': wgPrivateKey,
        'wgPeerPublicKey': wgPeerPublicKey,
        'wgPreSharedKey': wgPreSharedKey,
        'wgLocalAddress': wgLocalAddress,
        'wgReserved': wgReserved,
        'wgMtu': wgMtu,
        'detourTag': detourTag,
        'latencyMs': latencyMs,
        'packetLossRate': packetLossRate,
        'consumedBytes': consumedBytes,
        'multiplier': multiplier,
        'profileId': profileId,
        'ipLocation': ipLocation,
        'resolvedIp': resolvedIp,
        'rawSingBoxOutbound': rawSingBoxOutbound,
      };

  factory ProxyNode.fromJson(Map<String, dynamic> json) {
    final proto = ProxyProtocol.values.firstWhere(
      (e) => e.name == json['protocol'],
      orElse: () => ProxyProtocol.vless,
    );
    return ProxyNode(
      id: json['id'] as String,
      name: json['name'] as String,
      regionCode: (json['regionCode'] as String?) ?? inferRegionCode(json['name'] as String? ?? ''),
      protocol: proto,
      protocolBadge: (json['protocolBadge'] as String?) ?? proto.displayName,
      server: json['server'] as String,
      serverPort: (json['serverPort'] as num).toInt(),
      uuid: json['uuid'] as String?,
      password: json['password'] as String?,
      method: json['method'] as String?,
      alterId: (json['alterId'] as num?)?.toInt() ?? 0,
      tlsEnabled: (json['tlsEnabled'] as bool?) ?? false,
      sni: json['sni'] as String?,
      insecure: (json['insecure'] as bool?) ?? false,
      alpn: (json['alpn'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      utlsFingerprint: json['utlsFingerprint'] as String?,
      flow: json['flow'] as String?,
      realityEnabled: (json['realityEnabled'] as bool?) ?? false,
      realityPublicKey: json['realityPublicKey'] as String?,
      realityShortId: json['realityShortId'] as String?,
      transportType: (json['transportType'] as String?) ?? 'tcp',
      wsPath: json['wsPath'] as String?,
      wsHost: json['wsHost'] as String?,
      grpcServiceName: json['grpcServiceName'] as String?,
      upMbps: (json['upMbps'] as num?)?.toInt(),
      downMbps: (json['downMbps'] as num?)?.toInt(),
      obfsType: json['obfsType'] as String?,
      obfsPassword: json['obfsPassword'] as String?,
      congestionControl: json['congestionControl'] as String?,
      wgPrivateKey: json['wgPrivateKey'] as String?,
      wgPeerPublicKey: json['wgPeerPublicKey'] as String?,
      wgPreSharedKey: json['wgPreSharedKey'] as String?,
      wgLocalAddress: (json['wgLocalAddress'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          const ['172.16.0.2/32'],
      wgReserved: (json['wgReserved'] as List<dynamic>?)?.map((e) => (e as num).toInt()).toList(),
      wgMtu: (json['wgMtu'] as num?)?.toInt() ?? 1408,
      detourTag: json['detourTag'] as String?,
      latencyMs: (json['latencyMs'] as num?)?.toInt() ?? -1,
      packetLossRate: (json['packetLossRate'] as num?)?.toDouble() ?? 0.0,
      consumedBytes: (json['consumedBytes'] as num?)?.toInt() ?? 0,
      multiplier: (json['multiplier'] as String?) ?? '1.0x',
      profileId: (json['profileId'] as String?) ?? 'local',
      ipLocation: json['ipLocation'] as String?,
      resolvedIp: json['resolvedIp'] as String?,
      rawSingBoxOutbound: json['rawSingBoxOutbound'] as Map<String, dynamic>?,
    );
  }

  /// 根据节点名称智能识别国家/地区双字母简称
  static String inferRegionCode(String rawName) {
    final lower = rawName.toLowerCase();
    if (rawName.contains('香港') || lower.contains('hk') || lower.contains('hongkong') || lower.contains('hong kong')) {
      return 'HK';
    }
    if (rawName.contains('台湾') || rawName.contains('台北') || lower.contains('tw') || lower.contains('taiwan')) {
      return 'TW';
    }
    if (rawName.contains('日本') || rawName.contains('东京') || rawName.contains('大阪') || lower.contains('jp') || lower.contains('japan') || lower.contains('tokyo')) {
      return 'JP';
    }
    if (rawName.contains('新加坡') || rawName.contains('狮城') || lower.contains('sg') || lower.contains('singapore')) {
      return 'SG';
    }
    if (rawName.contains('美国') || rawName.contains('圣何塞') || rawName.contains('洛杉矶') || lower.contains('us') || lower.contains('united states')) {
      return 'US';
    }
    if (rawName.contains('韩国') || rawName.contains('首尔') || lower.contains('kr') || lower.contains('korea') || lower.contains('seoul')) {
      return 'KR';
    }
    if (rawName.contains('英国') || rawName.contains('伦敦') || lower.contains('uk') || lower.contains('london')) {
      return 'UK';
    }
    if (rawName.contains('德国') || rawName.contains('法兰克福') || lower.contains('de') || lower.contains('germany') || lower.contains('frankfurt')) {
      return 'DE';
    }
    return 'GL';
  }
}

/// 订阅配置模型（含 Subscription-Userinfo 流量消耗与到期日元数据）
class SubscriptionProfile {
  final String id;
  final String name;
  final String sourceFormat; // Clash YAML / sing-box JSON / URI Base64 / 本地节点池
  final String? url;
  final int uploadBytes;
  final int downloadBytes;
  final int totalBytes;
  final DateTime? expireAt;
  final DateTime updatedAt;
  final int autoUpdateHours;
  final bool updateViaProxy;
  final bool active;

  const SubscriptionProfile({
    required this.id,
    required this.name,
    required this.sourceFormat,
    this.url,
    this.uploadBytes = 0,
    this.downloadBytes = 0,
    this.totalBytes = 536870912000, // 默认 500 GB
    this.expireAt,
    required this.updatedAt,
    this.autoUpdateHours = 12,
    this.updateViaProxy = false,
    this.active = false,
  });

  int get usedBytes => uploadBytes + downloadBytes;
  double get usedGB => usedBytes / (1024 * 1024 * 1024);
  double get totalGB => totalBytes <= 0 ? 0 : totalBytes / (1024 * 1024 * 1024);
  double get usageRatio => totalBytes <= 0 ? 0.0 : (usedBytes / totalBytes).clamp(0.0, 1.0);

  int? get remainingDays {
    if (expireAt == null) return null;
    final diff = expireAt!.difference(DateTime.now()).inDays;
    return diff < 0 ? 0 : diff;
  }

  SubscriptionProfile copyWith({
    String? name,
    String? url,
    int? uploadBytes,
    int? downloadBytes,
    int? totalBytes,
    DateTime? expireAt,
    DateTime? updatedAt,
    bool? active,
  }) {
    return SubscriptionProfile(
      id: id,
      name: name ?? this.name,
      sourceFormat: sourceFormat,
      url: url ?? this.url,
      uploadBytes: uploadBytes ?? this.uploadBytes,
      downloadBytes: downloadBytes ?? this.downloadBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      expireAt: expireAt ?? this.expireAt,
      updatedAt: updatedAt ?? this.updatedAt,
      autoUpdateHours: autoUpdateHours,
      updateViaProxy: updateViaProxy,
      active: active ?? this.active,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sourceFormat': sourceFormat,
        'url': url,
        'uploadBytes': uploadBytes,
        'downloadBytes': downloadBytes,
        'totalBytes': totalBytes,
        'expireAt': expireAt?.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'autoUpdateHours': autoUpdateHours,
        'updateViaProxy': updateViaProxy,
        'active': active,
      };

  factory SubscriptionProfile.fromJson(Map<String, dynamic> json) {
    return SubscriptionProfile(
      id: json['id'] as String,
      name: json['name'] as String,
      sourceFormat: (json['sourceFormat'] as String?) ?? '通用订阅',
      url: json['url'] as String?,
      uploadBytes: (json['uploadBytes'] as num?)?.toInt() ?? 0,
      downloadBytes: (json['downloadBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 536870912000,
      expireAt: json['expireAt'] != null ? DateTime.tryParse(json['expireAt'] as String) : null,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
      autoUpdateHours: (json['autoUpdateHours'] as num?)?.toInt() ?? 12,
      updateViaProxy: (json['updateViaProxy'] as bool?) ?? false,
      active: (json['active'] as bool?) ?? false,
    );
  }

  /// 解析机场标准 HTTP 响应头 Subscription-Userinfo: upload=123; download=456; total=1000; expire=1798761600
  static ({int upload, int download, int total, DateTime? expire})? parseUserInfoHeader(String? headerValue) {
    if (headerValue == null || headerValue.trim().isEmpty) return null;
    int up = 0, down = 0, total = 0;
    DateTime? exp;
    for (final part in headerValue.split(';')) {
      final kv = part.trim().split('=');
      if (kv.length != 2) continue;
      final key = kv[0].trim().toLowerCase();
      final val = int.tryParse(kv[1].trim());
      if (val == null) continue;
      if (key == 'upload') up = val;
      if (key == 'download') down = val;
      if (key == 'total') total = val;
      if (key == 'expire' && val > 0) {
        exp = DateTime.fromMillisecondsSinceEpoch(val * 1000);
      }
    }
    return (upload: up, download: down, total: total, expire: exp);
  }
}

/// 实时活跃连接模型（对应 sing-box Clash API /connections 遥测结构）
class ActiveConnectionItem {
  final String id;
  final String targetHost;
  final String processName;
  final String networkType; // TCP / UDP (QUIC)
  final String matchedRule;
  final String outboundChain;
  final String chainCategory; // 'proxy' | 'direct' | 'reject'
  final int downloadBytes;
  final int uploadBytes;

  const ActiveConnectionItem({
    required this.id,
    required this.targetHost,
    required this.processName,
    required this.networkType,
    required this.matchedRule,
    required this.outboundChain,
    required this.chainCategory,
    required this.downloadBytes,
    required this.uploadBytes,
  });

  String get formattedDownload => formatBytes(downloadBytes);
  String get formattedUpload => formatBytes(uploadBytes);

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

/// 链式代理：流量先经【前置代理】(入口/中转)，再由【落地代理】(出口) 访问目标
/// 最终出口 IP = 落地节点。对应 sing-box outbound 的 `detour` 字段。
class ProxyChain {
  static const String autoBestId = '__AUTO_BEST__';

  final String id;
  final String name;
  final String frontNodeId; // 前置节点 id，或 [autoBestId] 表示使用自动选优组
  final String frontKey; // 节点指纹（name|server|port），订阅更新后 id 变化时用于重新匹配
  final String landingNodeId;
  final String landingKey;

  const ProxyChain({
    required this.id,
    required this.name,
    required this.frontNodeId,
    required this.frontKey,
    required this.landingNodeId,
    required this.landingKey,
  });

  static String nodeKey(ProxyNode n) => '${n.name}|${n.server}|${n.serverPort}';

  /// 先按 id 匹配，失败后按指纹匹配（订阅更新后节点 id 会重新生成）
  static ProxyNode? resolveNode(List<ProxyNode> nodes, String id, String key) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    if (key.isEmpty) return null;
    for (final n in nodes) {
      if (nodeKey(n) == key) return n;
    }
    return null;
  }

  ProxyChain copyWith({
    String? name,
    String? frontNodeId,
    String? frontKey,
    String? landingNodeId,
    String? landingKey,
  }) =>
      ProxyChain(
        id: id,
        name: name ?? this.name,
        frontNodeId: frontNodeId ?? this.frontNodeId,
        frontKey: frontKey ?? this.frontKey,
        landingNodeId: landingNodeId ?? this.landingNodeId,
        landingKey: landingKey ?? this.landingKey,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'frontNodeId': frontNodeId,
        'frontKey': frontKey,
        'landingNodeId': landingNodeId,
        'landingKey': landingKey,
      };

  factory ProxyChain.fromJson(Map<String, dynamic> json) => ProxyChain(
        id: json['id'] as String,
        name: (json['name'] as String?) ?? '链式代理',
        frontNodeId: json['frontNodeId'] as String,
        frontKey: (json['frontKey'] as String?) ?? '',
        landingNodeId: json['landingNodeId'] as String,
        landingKey: (json['landingKey'] as String?) ?? '',
      );
}

/// 自定义分流规则条目
class CustomRoutingRule {
  final String id;
  final String matchType; // domain_suffix, domain_keyword, ip_cidr, process_name
  final String pattern;
  final String action; // proxy, direct, block
  final String? targetOutboundId; // action == 'proxy' 时可选指定的节点或链式代理 ID
  final String? targetOutboundName; // 规则展示用出口名称（支持链式落地识别）

  const CustomRoutingRule({
    required this.id,
    required this.matchType,
    required this.pattern,
    required this.action,
    this.targetOutboundId,
    this.targetOutboundName,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'matchType': matchType,
        'pattern': pattern,
        'action': action,
        if (targetOutboundId != null && targetOutboundId!.isNotEmpty)
          'targetOutboundId': targetOutboundId,
        if (targetOutboundName != null && targetOutboundName!.isNotEmpty)
          'targetOutboundName': targetOutboundName,
      };

  factory CustomRoutingRule.fromJson(Map<String, dynamic> json) => CustomRoutingRule(
        id: json['id'] as String,
        matchType: json['matchType'] as String,
        pattern: json['pattern'] as String,
        action: json['action'] as String,
        targetOutboundId: (json['targetOutboundId'] as String?)?.isNotEmpty == true
            ? json['targetOutboundId'] as String
            : null,
        targetOutboundName: (json['targetOutboundName'] as String?)?.isNotEmpty == true
            ? json['targetOutboundName'] as String
            : null,
      );

  static String encodeList(List<CustomRoutingRule> rules) =>
      jsonEncode(rules.map((r) => r.toJson()).toList());

  static List<CustomRoutingRule> decodeList(String raw) {
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => CustomRoutingRule.fromJson(e as Map<String, dynamic>)).toList();
  }
}
