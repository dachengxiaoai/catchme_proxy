import 'dart:convert';
import 'package:yaml/yaml.dart';
import '../models/proxy_models.dart';

/// 解析结果封装
class ParsedSubscriptionResult {
  final String detectedFormat;
  final List<ProxyNode> nodes;

  const ParsedSubscriptionResult({
    required this.detectedFormat,
    required this.nodes,
  });
}

/// 全协议订阅与单节点统一解析器
/// 支持：
/// 1. 单行或多行分享链接 (vless://, vmess://, hy2://, hysteria2://, tuic://, trojan://, ss://, wg://, wireguard://, anytls://, socks://, http://)
/// 2. Base64 编码订阅内容（兼容标准 Base64 与 URL-Safe 无填充 Base64）
/// 3. Clash / Mihomo YAML 订阅配置（完整提取 proxies 数组各协议字段）
/// 4. sing-box 原生 JSON 配置文件（提取 outbounds）
/// 5. SIP008 Shadowsocks JSON 订阅格式
class UnifiedProfileParser {
  static ParsedSubscriptionResult parseContent(
    String rawContent, {
    String profileId = 'local',
  }) {
    final trimmed = rawContent.trim();
    if (trimmed.isEmpty) {
      return const ParsedSubscriptionResult(detectedFormat: '空内容', nodes: []);
    }

    // 1. 尝试 JSON (sing-box 原生配置 或 SIP008 格式)
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          if (decoded['outbounds'] is List) {
            final nodes = _parseSingBoxOutbounds(
              decoded['outbounds'] as List<dynamic>,
              profileId: profileId,
            );
            if (nodes.isNotEmpty) {
              return ParsedSubscriptionResult(
                detectedFormat: 'sing-box JSON',
                nodes: nodes,
              );
            }
          }
          if (decoded['servers'] is List) {
            final nodes = _parseSip008Servers(
              decoded['servers'] as List<dynamic>,
              profileId: profileId,
            );
            return ParsedSubscriptionResult(
              detectedFormat: 'SIP008 JSON',
              nodes: nodes,
            );
          }
        }
      } catch (_) {
        // 非合法 JSON，继续后续嗅探
      }
    }

    // 2. 尝试 Clash / Mihomo YAML (包含 proxies: 关键字)
    if (trimmed.contains('proxies:')) {
      try {
        final doc = loadYaml(trimmed);
        if (doc is YamlMap && doc['proxies'] is YamlList) {
          final nodes = _parseClashProxies(
            doc['proxies'] as YamlList,
            profileId: profileId,
          );
          if (nodes.isNotEmpty) {
            return ParsedSubscriptionResult(
              detectedFormat: 'Clash / Mihomo YAML',
              nodes: nodes,
            );
          }
        }
      } catch (_) {
        // YAML 解析失败则继续尝试 URI / Base64
      }
    }

    // 3. 尝试明文多行 URI 链接
    if (_looksLikeUriList(trimmed)) {
      final nodes = _parseUriLines(trimmed, profileId: profileId);
      return ParsedSubscriptionResult(
        detectedFormat: nodes.length == 1 ? '单节点 URI 链接' : '多节点 URI 列表',
        nodes: nodes,
      );
    }

    // 4. 尝试 Base64 解码后再识别 (通用机场订阅标准格式)
    final decodedText = _tryDecodeBase64(trimmed);
    if (decodedText != null && decodedText.trim().isNotEmpty) {
      if (_looksLikeUriList(decodedText)) {
        final nodes = _parseUriLines(decodedText, profileId: profileId);
        return ParsedSubscriptionResult(
          detectedFormat: 'Base64 通用订阅',
          nodes: nodes,
        );
      }
      if (decodedText.contains('proxies:')) {
        try {
          final doc = loadYaml(decodedText);
          if (doc is YamlMap && doc['proxies'] is YamlList) {
            final nodes = _parseClashProxies(
              doc['proxies'] as YamlList,
              profileId: profileId,
            );
            return ParsedSubscriptionResult(
              detectedFormat: 'Base64 Clash YAML',
              nodes: nodes,
            );
          }
        } catch (_) {}
      }
    }

    return const ParsedSubscriptionResult(detectedFormat: '未识别格式', nodes: []);
  }

  static bool _looksLikeUriList(String text) {
    final lower = text.toLowerCase();
    const schemes = [
      'vless://',
      'vmess://',
      'hy2://',
      'hysteria2://',
      'tuic://',
      'trojan://',
      'ss://',
      'wg://',
      'wireguard://',
      'anytls://',
      'naive+https://',
      'socks://',
      'socks5://',
      'http://',
      'https://',
    ];
    return schemes.any(lower.contains);
  }

  static String? _tryDecodeBase64(String input) {
    try {
      final clean = input
          .replaceAll(RegExp(r'\s+'), '')
          .replaceAll('-', '+')
          .replaceAll('_', '/')
          .replaceAll('=', '');
      if (clean.isEmpty || clean.length % 4 == 1) return null;
      final padLen = (4 - clean.length % 4) % 4;
      final padded = clean + ('=' * padLen);
      return utf8.decode(base64Decode(padded), allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static List<ProxyNode> _parseUriLines(String content, {required String profileId}) {
    final lines = content
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.startsWith('#') && !e.startsWith('//'));

    final List<ProxyNode> result = [];
    int idx = 0;
    for (final line in lines) {
      final parsed = parseSingleUri(line, profileId: profileId, seq: idx++);
      if (parsed != null) {
        result.add(parsed);
      }
    }
    return result;
  }

  /// 解析单条协议分享链接
  static ProxyNode? parseSingleUri(
    String uriStr, {
    String profileId = 'local',
    int seq = 0,
  }) {
    final lower = uriStr.toLowerCase();
    try {
      if (lower.startsWith('vmess://')) {
        return _parseVmessUri(uriStr, profileId: profileId, seq: seq);
      }
      if (lower.startsWith('ss://')) {
        return _parseShadowsocksUri(uriStr, profileId: profileId, seq: seq);
      }

      // 先安全剥离 # 后的节点名称，兼容机场常见的未编码空格、中文与特殊符号备注
      String mainPart = uriStr;
      String rawFragment = '';
      final hashIndex = uriStr.indexOf('#');
      if (hashIndex != -1) {
        mainPart = uriStr.substring(0, hashIndex).trim();
        rawFragment = uriStr.substring(hashIndex + 1).trim();
      }

      final uri = Uri.parse(mainPart);
      final scheme = uri.scheme.toLowerCase();
      String decodedName = rawFragment;
      if (rawFragment.contains('%')) {
        try {
          decodedName = Uri.decodeComponent(rawFragment);
        } catch (_) {}
      }
      final name = decodedName.isNotEmpty
          ? decodedName
          : '${scheme.toUpperCase()}-${uri.host}:${uri.hasPort ? uri.port : 443}';
      final q = uri.queryParameters;
      final id = '${profileId}_${DateTime.now().microsecondsSinceEpoch}_$seq';

      switch (scheme) {
        case 'vless':
          final security = (q['security'] ?? 'none').toLowerCase();
          final isReality = security == 'reality';
          final isTls = isReality || security == 'tls';
          final transport = (q['type'] ?? 'tcp').toLowerCase();
          final flow = q['flow'];
          final badge = isReality
              ? 'VLESS · Reality'
              : (flow != null && flow.contains('vision')
                  ? 'VLESS · Vision'
                  : 'VLESS · ${transport.toUpperCase()}');
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.vless,
            protocolBadge: badge,
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : 443,
            uuid: Uri.decodeComponent(uri.userInfo),
            tlsEnabled: isTls,
            sni: q['sni'] ?? q['servername'] ?? uri.host,
            insecure: q['allowInsecure'] == '1' || q['insecure'] == '1',
            alpn: q['alpn'] != null ? q['alpn']!.split(',') : const [],
            utlsFingerprint: q['fp'] ?? 'chrome',
            flow: flow,
            realityEnabled: isReality,
            realityPublicKey: q['pbk'],
            realityShortId: q['sid'],
            transportType: transport,
            wsPath: q['path'],
            wsHost: q['host'],
            grpcServiceName: q['serviceName'],
            profileId: profileId,
          );

        case 'hy2':
        case 'hysteria2':
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.hysteria2,
            protocolBadge: 'Hysteria 2',
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : 443,
            password: Uri.decodeComponent(uri.userInfo),
            tlsEnabled: true,
            sni: q['sni'] ?? uri.host,
            insecure: q['insecure'] == '1' || q['insecure'] == 'true',
            alpn: q['alpn'] != null ? q['alpn']!.split(',') : const ['h3'],
            obfsType: q['obfs'],
            obfsPassword: q['obfs-password'],
            upMbps: int.tryParse(q['upmbps'] ?? ''),
            downMbps: int.tryParse(q['downmbps'] ?? ''),
            profileId: profileId,
          );

        case 'tuic':
          final userParts = Uri.decodeComponent(uri.userInfo).split(':');
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.tuic,
            protocolBadge: 'TUIC v5',
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : 443,
            uuid: userParts.isNotEmpty ? userParts[0] : '',
            password: userParts.length > 1 ? userParts.sublist(1).join(':') : (q['password'] ?? ''),
            tlsEnabled: true,
            sni: q['sni'] ?? uri.host,
            insecure: q['allow_insecure'] == '1' || q['insecure'] == '1',
            alpn: q['alpn'] != null ? q['alpn']!.split(',') : const ['h3'],
            congestionControl: q['congestion_control'] ?? 'bbr',
            profileId: profileId,
          );

        case 'trojan':
          final security = (q['security'] ?? 'tls').toLowerCase();
          final isReality = security == 'reality';
          final transport = (q['type'] ?? 'tcp').toLowerCase();
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.trojan,
            protocolBadge: isReality ? 'Trojan · Reality' : 'Trojan · TLS',
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : 443,
            password: Uri.decodeComponent(uri.userInfo),
            tlsEnabled: true,
            sni: q['sni'] ?? q['peer'] ?? uri.host,
            insecure: q['allowInsecure'] == '1',
            utlsFingerprint: q['fp'] ?? 'chrome',
            realityEnabled: isReality,
            realityPublicKey: q['pbk'],
            realityShortId: q['sid'],
            transportType: transport,
            wsPath: q['path'],
            wsHost: q['host'],
            grpcServiceName: q['serviceName'],
            profileId: profileId,
          );

        case 'wg':
        case 'wireguard':
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.wireguard,
            protocolBadge: 'WireGuard',
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : 51820,
            wgPrivateKey: Uri.decodeComponent(uri.userInfo),
            wgPeerPublicKey: q['publickey'] ?? q['peer_public_key'],
            wgPreSharedKey: q['presharedkey'],
            wgLocalAddress: q['address'] != null ? q['address']!.split(',') : const ['172.16.0.2/32'],
            wgMtu: int.tryParse(q['mtu'] ?? '1408') ?? 1408,
            profileId: profileId,
          );

        case 'anytls':
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.anytls,
            protocolBadge: 'AnyTLS',
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : 443,
            password: Uri.decodeComponent(uri.userInfo),
            tlsEnabled: true,
            sni: q['sni'] ?? uri.host,
            insecure: q['insecure'] == '1',
            utlsFingerprint: q['fp'] ?? 'chrome',
            profileId: profileId,
          );

        case 'socks':
        case 'socks5':
          final up = Uri.decodeComponent(uri.userInfo).split(':');
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.socks,
            protocolBadge: 'SOCKS5',
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : 1080,
            uuid: up.isNotEmpty && up[0].isNotEmpty ? up[0] : null,
            password: up.length > 1 ? up.sublist(1).join(':') : null,
            profileId: profileId,
          );

        case 'http':
        case 'https':
          final up = Uri.decodeComponent(uri.userInfo).split(':');
          final useTls = scheme == 'https';
          return ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.http,
            protocolBadge: useTls ? 'HTTPS' : 'HTTP',
            server: uri.host,
            serverPort: uri.hasPort ? uri.port : (useTls ? 443 : 8080),
            uuid: up.isNotEmpty && up[0].isNotEmpty ? up[0] : null,
            password: up.length > 1 ? up.sublist(1).join(':') : null,
            tlsEnabled: useTls,
            sni: useTls ? (q['sni'] ?? uri.host) : null,
            insecure: q['insecure'] == '1' || q['allowInsecure'] == '1',
            profileId: profileId,
          );
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// 解析经典 vmess://Base64(JSON) 分享链接
  static ProxyNode? _parseVmessUri(String uriStr, {required String profileId, required int seq}) {
    final payload = uriStr.substring('vmess://'.length).trim();
    final decoded = _tryDecodeBase64(payload);
    if (decoded == null) return null;
    final map = jsonDecode(decoded) as Map<String, dynamic>;
    final name = (map['ps'] ?? map['remarks'] ?? 'VMess 节点').toString();
    final net = (map['net'] ?? 'tcp').toString().toLowerCase();
    final tls = (map['tls'] ?? '').toString().toLowerCase() == 'tls';
    return ProxyNode(
      id: '${profileId}_vmess_${DateTime.now().microsecondsSinceEpoch}_$seq',
      name: name,
      regionCode: ProxyNode.inferRegionCode(name),
      protocol: ProxyProtocol.vmess,
      protocolBadge: 'VMess · ${net.toUpperCase()}',
      server: map['add'].toString(),
      serverPort: int.tryParse(map['port'].toString()) ?? 443,
      uuid: map['id']?.toString(),
      alterId: int.tryParse(map['aid']?.toString() ?? '0') ?? 0,
      method: (map['scy'] ?? 'auto').toString(),
      tlsEnabled: tls,
      sni: (map['sni'] ?? map['host'] ?? map['add']).toString(),
      utlsFingerprint: map['fp']?.toString(),
      transportType: net,
      wsPath: map['path']?.toString(),
      wsHost: map['host']?.toString(),
      grpcServiceName: map['path']?.toString(),
      profileId: profileId,
    );
  }

  /// 解析 SIP002 / Legacy Shadowsocks (含 SS-2022) 分享链接
  static ProxyNode? _parseShadowsocksUri(String uriStr, {required String profileId, required int seq}) {
    String body = uriStr.substring('ss://'.length);
    String name = 'Shadowsocks';
    final hashIdx = body.indexOf('#');
    if (hashIdx != -1) {
      final rawFrag = body.substring(hashIdx + 1).trim();
      try {
        name = rawFrag.contains('%') ? Uri.decodeComponent(rawFrag) : rawFrag;
      } catch (_) {
        name = rawFrag;
      }
      body = body.substring(0, hashIdx).trim();
    }
    final qIdx = body.indexOf('?');
    if (qIdx != -1) {
      body = body.substring(0, qIdx);
    }

    String method = 'aes-256-gcm';
    String password = '';
    String host = '';
    int port = 8388;

    if (body.contains('@')) {
      final parts = body.split('@');
      final userPart = parts[0];
      final hostPart = parts[1];
      final decodedUser = _tryDecodeBase64(userPart) ?? Uri.decodeComponent(userPart);
      final colonIdx = decodedUser.indexOf(':');
      if (colonIdx != -1) {
        method = decodedUser.substring(0, colonIdx);
        password = decodedUser.substring(colonIdx + 1);
      }
      final lastColon = hostPart.lastIndexOf(':');
      host = hostPart.substring(0, lastColon);
      port = int.tryParse(hostPart.substring(lastColon + 1)) ?? 8388;
    } else {
      final full = _tryDecodeBase64(body);
      if (full == null) return null;
      final atIdx = full.lastIndexOf('@');
      if (atIdx == -1) return null;
      final userPart = full.substring(0, atIdx);
      final hostPart = full.substring(atIdx + 1);
      final colonIdx = userPart.indexOf(':');
      method = userPart.substring(0, colonIdx);
      password = userPart.substring(colonIdx + 1);
      final lastColon = hostPart.lastIndexOf(':');
      host = hostPart.substring(0, lastColon);
      port = int.tryParse(hostPart.substring(lastColon + 1)) ?? 8388;
    }

    final is2022 = method.startsWith('2022-');
    return ProxyNode(
      id: '${profileId}_ss_${DateTime.now().microsecondsSinceEpoch}_$seq',
      name: name,
      regionCode: ProxyNode.inferRegionCode(name),
      protocol: ProxyProtocol.shadowsocks,
      protocolBadge: is2022 ? 'SS-2022' : 'Shadowsocks',
      server: host,
      serverPort: port,
      method: method,
      password: password,
      profileId: profileId,
    );
  }

  /// 解析 Clash / Mihomo YAML proxies 数组
  static List<ProxyNode> _parseClashProxies(YamlList list, {required String profileId}) {
    final List<ProxyNode> nodes = [];
    int seq = 0;
    for (final item in list) {
      if (item is! YamlMap) continue;
      final type = (item['type'] ?? '').toString().toLowerCase();
      final name = (item['name'] ?? '未命名节点').toString();
      final server = (item['server'] ?? '').toString();
      final port = int.tryParse((item['port'] ?? '443').toString()) ?? 443;
      if (server.isEmpty) continue;
      final id = '${profileId}_clash_${DateTime.now().microsecondsSinceEpoch}_${seq++}';
      final network = (item['network'] ?? 'tcp').toString().toLowerCase();
      final wsOpts = item['ws-opts'] as YamlMap?;
      final grpcOpts = item['grpc-opts'] as YamlMap?;
      final realityOpts = item['reality-opts'] as YamlMap?;

      switch (type) {
        case 'vless':
          final isReality = realityOpts != null;
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.vless,
            protocolBadge: isReality ? 'VLESS · Reality' : 'VLESS · ${network.toUpperCase()}',
            server: server,
            serverPort: port,
            uuid: item['uuid']?.toString(),
            tlsEnabled: item['tls'] == true || isReality,
            sni: (item['servername'] ?? item['sni'] ?? server).toString(),
            insecure: item['skip-cert-verify'] == true,
            utlsFingerprint: (item['client-fingerprint'] ?? 'chrome').toString(),
            flow: item['flow']?.toString(),
            realityEnabled: isReality,
            realityPublicKey: realityOpts?['public-key']?.toString(),
            realityShortId: realityOpts?['short-id']?.toString(),
            transportType: network,
            wsPath: wsOpts?['path']?.toString(),
            wsHost: (wsOpts?['headers'] as YamlMap?)?['Host']?.toString(),
            grpcServiceName: grpcOpts?['grpc-service-name']?.toString(),
            profileId: profileId,
          ));
          break;

        case 'vmess':
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.vmess,
            protocolBadge: 'VMess · ${network.toUpperCase()}',
            server: server,
            serverPort: port,
            uuid: item['uuid']?.toString(),
            alterId: int.tryParse((item['alterId'] ?? '0').toString()) ?? 0,
            method: (item['cipher'] ?? 'auto').toString(),
            tlsEnabled: item['tls'] == true,
            sni: (item['servername'] ?? item['sni'] ?? server).toString(),
            insecure: item['skip-cert-verify'] == true,
            transportType: network,
            wsPath: wsOpts?['path']?.toString(),
            wsHost: (wsOpts?['headers'] as YamlMap?)?['Host']?.toString(),
            grpcServiceName: grpcOpts?['grpc-service-name']?.toString(),
            profileId: profileId,
          ));
          break;

        case 'hysteria2':
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.hysteria2,
            protocolBadge: 'Hysteria 2',
            server: server,
            serverPort: port,
            password: item['password']?.toString(),
            tlsEnabled: true,
            sni: (item['sni'] ?? server).toString(),
            insecure: item['skip-cert-verify'] == true,
            obfsType: item['obfs']?.toString(),
            obfsPassword: item['obfs-password']?.toString(),
            profileId: profileId,
          ));
          break;

        case 'tuic':
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.tuic,
            protocolBadge: 'TUIC v5',
            server: server,
            serverPort: port,
            uuid: item['uuid']?.toString(),
            password: item['password']?.toString(),
            tlsEnabled: true,
            sni: (item['sni'] ?? server).toString(),
            insecure: item['skip-cert-verify'] == true,
            congestionControl: (item['congestion-controller'] ?? 'bbr').toString(),
            profileId: profileId,
          ));
          break;

        case 'trojan':
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.trojan,
            protocolBadge: realityOpts != null ? 'Trojan · Reality' : 'Trojan · TLS',
            server: server,
            serverPort: port,
            password: item['password']?.toString(),
            tlsEnabled: true,
            sni: (item['sni'] ?? server).toString(),
            insecure: item['skip-cert-verify'] == true,
            realityEnabled: realityOpts != null,
            realityPublicKey: realityOpts?['public-key']?.toString(),
            realityShortId: realityOpts?['short-id']?.toString(),
            transportType: network,
            wsPath: wsOpts?['path']?.toString(),
            grpcServiceName: grpcOpts?['grpc-service-name']?.toString(),
            profileId: profileId,
          ));
          break;

        case 'ss':
          final cipher = (item['cipher'] ?? 'aes-256-gcm').toString();
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.shadowsocks,
            protocolBadge: cipher.startsWith('2022-') ? 'SS-2022' : 'Shadowsocks',
            server: server,
            serverPort: port,
            method: cipher,
            password: item['password']?.toString(),
            profileId: profileId,
          ));
          break;

        case 'wireguard':
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: ProxyProtocol.wireguard,
            protocolBadge: 'WireGuard',
            server: server,
            serverPort: port,
            wgPrivateKey: item['private-key']?.toString(),
            wgPeerPublicKey: item['public-key']?.toString(),
            wgLocalAddress: [if (item['ip'] != null) '${item['ip']}/32'],
            wgMtu: int.tryParse((item['mtu'] ?? '1408').toString()) ?? 1408,
            profileId: profileId,
          ));
          break;

        case 'socks5':
        case 'http':
          final isHttp = type == 'http';
          final useTls = isHttp && item['tls'] == true;
          nodes.add(ProxyNode(
            id: id,
            name: name,
            regionCode: ProxyNode.inferRegionCode(name),
            protocol: isHttp ? ProxyProtocol.http : ProxyProtocol.socks,
            protocolBadge: isHttp ? (useTls ? 'HTTPS' : 'HTTP') : 'SOCKS5',
            server: server,
            serverPort: port,
            uuid: item['username']?.toString(),
            password: item['password']?.toString(),
            tlsEnabled: useTls,
            sni: useTls ? (item['sni'] ?? server).toString() : null,
            insecure: item['skip-cert-verify'] == true,
            profileId: profileId,
          ));
          break;
      }
    }
    return nodes;
  }

  /// 解析原生 sing-box JSON outbounds 列表
  static List<ProxyNode> _parseSingBoxOutbounds(List<dynamic> outbounds, {required String profileId}) {
    const ignoredTypes = {'direct', 'block', 'dns', 'selector', 'urltest'};
    final List<ProxyNode> nodes = [];
    int seq = 0;
    for (final raw in outbounds) {
      if (raw is! Map<String, dynamic>) continue;
      final type = (raw['type'] ?? '').toString().toLowerCase();
      if (ignoredTypes.contains(type) || type.isEmpty) continue;
      final tag = (raw['tag'] ?? '$type-$seq').toString();
      final server = (raw['server'] ?? '').toString();
      final port = (raw['server_port'] as num?)?.toInt() ?? 443;
      if (server.isEmpty) continue;

      final proto = switch (type) {
        'vless' => ProxyProtocol.vless,
        'vmess' => ProxyProtocol.vmess,
        'hysteria2' => ProxyProtocol.hysteria2,
        'tuic' => ProxyProtocol.tuic,
        'trojan' => ProxyProtocol.trojan,
        'shadowsocks' => ProxyProtocol.shadowsocks,
        'wireguard' => ProxyProtocol.wireguard,
        'anytls' => ProxyProtocol.anytls,
        'ssh' => ProxyProtocol.ssh,
        'socks' => ProxyProtocol.socks,
        'http' => ProxyProtocol.http,
        _ => ProxyProtocol.vless,
      };

      nodes.add(ProxyNode(
        id: '${profileId}_sb_${DateTime.now().microsecondsSinceEpoch}_${seq++}',
        name: tag,
        regionCode: ProxyNode.inferRegionCode(tag),
        protocol: proto,
        protocolBadge: proto.displayName,
        server: server,
        serverPort: port,
        profileId: profileId,
        rawSingBoxOutbound: raw,
      ));
    }
    return nodes;
  }

  /// 解析 SIP008 标准 Shadowsocks JSON
  static List<ProxyNode> _parseSip008Servers(List<dynamic> servers, {required String profileId}) {
    final List<ProxyNode> nodes = [];
    int seq = 0;
    for (final s in servers) {
      if (s is! Map<String, dynamic>) continue;
      final name = (s['remarks'] ?? 'SS-$seq').toString();
      final method = (s['method'] ?? 'aes-256-gcm').toString();
      nodes.add(ProxyNode(
        id: '${profileId}_sip_${DateTime.now().microsecondsSinceEpoch}_${seq++}',
        name: name,
        regionCode: ProxyNode.inferRegionCode(name),
        protocol: ProxyProtocol.shadowsocks,
        protocolBadge: method.startsWith('2022-') ? 'SS-2022' : 'Shadowsocks',
        server: s['server'].toString(),
        serverPort: (s['server_port'] as num?)?.toInt() ?? 8388,
        method: method,
        password: s['password']?.toString(),
        profileId: profileId,
      ));
    }
    return nodes;
  }
}
