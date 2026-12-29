import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:catchme_proxy/core/clash_api/clash_api_client.dart';
import 'package:catchme_proxy/core/config_compiler/singbox_config_compiler.dart';
import 'package:catchme_proxy/core/engine/core_engine_bridge.dart';
import 'package:catchme_proxy/core/models/proxy_models.dart';
import 'package:catchme_proxy/core/parser/unified_profile_parser.dart';
import 'package:catchme_proxy/core/state/app_controller.dart';

void main() {
  group('UnifiedProfileParser 全协议解析测试', () {
    test('应正确解析 VLESS-Reality 分享链接', () {
      const uri =
          'vless://7c9d2b11-8a1e-44e2-a119-0092bc81e7f1@kr-seoul.example.com:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.apple.com&fp=chrome&pbk=mK9xYz_DemoKey&sid=6ba8#%E9%9F%A9%E5%9B%BD%E9%A6%96%E5%B0%94%20Reality';
      final result = UnifiedProfileParser.parseContent(uri);

      expect(result.nodes.length, 1);
      final node = result.nodes.first;
      expect(node.protocol, ProxyProtocol.vless);
      expect(node.realityEnabled, isTrue);
      expect(node.realityPublicKey, 'mK9xYz_DemoKey');
      expect(node.flow, 'xtls-rprx-vision');
      expect(node.regionCode, 'KR');
    });

    test('应正确解析 Hysteria2、TUIC v5 与 SS-2022 多行混合节点池', () {
      const multiLines = '''
hy2://pass123@hk-hy2.example.com:8443?sni=hk-hy2.example.com&obfs=salamander&obfs-password=obfspw#香港 Hysteria2
tuic://9f4c8a10-6b2e-4f1a-9d31-cc82e7a109b4:tuicpass@tw.example.com:443?congestion_control=bbr&alpn=h3#台湾 TUIC
ss://MjAyMi1ibGFrZTMtYWVzLTI1Ni1nY206ZGVtbzIwMjJrZXk@us-ss.example.com:8388#美国 SS2022
''';
      final result = UnifiedProfileParser.parseContent(multiLines);
      expect(result.nodes.length, 3, reason: 'Parsed: ${result.nodes.map((e) => e.name).toList()}');
      expect(result.nodes[0].protocol, ProxyProtocol.hysteria2);
      expect(result.nodes[1].protocol, ProxyProtocol.tuic);
      expect(result.nodes[2].protocol, ProxyProtocol.shadowsocks);
      expect(result.nodes[2].protocolBadge, 'SS-2022');
    });

    test('应正确解码 Base64 编码订阅内容', () {
      const plain = 'trojan://secretpw@sg.example.com:443?sni=sg.example.com#新加坡 Trojan\n';
      final b64 = base64Encode(utf8.encode(plain));
      final result = UnifiedProfileParser.parseContent(b64);

      expect(result.detectedFormat, 'Base64 通用订阅');
      expect(result.nodes.length, 1);
      expect(result.nodes.first.protocol, ProxyProtocol.trojan);
      expect(result.nodes.first.regionCode, 'SG');
    });

    test('应正确解析 Clash / Mihomo YAML 订阅配置', () {
      const clashYaml = '''
proxies:
  - name: "日本东京 VLESS"
    type: vless
    server: jp.example.com
    port: 443
    uuid: 9f4c8a10-6b2e-4f1a-9d31-cc82e7a109b4
    tls: true
    servername: www.microsoft.com
    reality-opts:
      public-key: DemoRealityPubKey
      short-id: 1a2b
  - name: "香港 Hysteria2"
    type: hysteria2
    server: hk.example.com
    port: 443
    password: hy2password
''';
      final result = UnifiedProfileParser.parseContent(clashYaml);
      expect(result.detectedFormat, 'Clash / Mihomo YAML');
      expect(result.nodes.length, 2);
      expect(result.nodes[0].realityEnabled, isTrue);
      expect(result.nodes[1].protocol, ProxyProtocol.hysteria2);
    });

    test('应正确解析机场 Subscription-Userinfo 流量响应头', () {
      const header = 'upload=1073741824; download=5368709120; total=107374182400; expire=1893456000';
      final info = SubscriptionProfile.parseUserInfoHeader(header);
      expect(info, isNotNull);
      expect(info!.upload, 1073741824);
      expect(info.download, 5368709120);
      expect(info.total, 107374182400);
      expect(info.expire, isNotNull);
    });
  });

  group('SingBoxConfigCompiler 配置编译器测试', () {
    test('链式代理应生成带 detour 的落地 outbound 并加入 PROXY 选择器', () {
      const front = ProxyNode(
        id: 'front1',
        name: '香港中转',
        regionCode: 'HK',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'hk.relay.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );
      const landing = ProxyNode(
        id: 'land1',
        name: '美国住宅',
        regionCode: 'US',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '203.0.113.9',
        serverPort: 1080,
      );
      const chain = ProxyChain(
        id: 'c1',
        name: '港转美',
        frontNodeId: 'front1',
        frontKey: '',
        landingNodeId: 'land1',
        landingKey: '',
      );
      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [front, landing],
        selectedNodeId: 'c1',
        options: const CompilerOptions(),
        chains: const [chain],
      );
      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final chained = outbounds.firstWhere((o) => o['tag'] == '⛓ 港转美');
      expect(chained['detour'], '香港中转');
      expect(chained['server'], '203.0.113.9');
      final selector = outbounds.firstWhere((o) => o['tag'] == 'PROXY');
      expect(selector['default'], '⛓ 港转美');
      expect((selector['outbounds'] as List).contains('⛓ 港转美'), isTrue);
    });

    test('开启 TUN 与 Fake-IP 时应正确生成 tun-in、dns-fakeip 与 SRS 分流规则', () {
      const node = ProxyNode(
        id: 'hk0001',
        name: '香港专线',
        regionCode: 'HK',
        protocol: ProxyProtocol.vless,
        protocolBadge: 'VLESS · Reality',
        server: 'hk.example.com',
        serverPort: 443,
        uuid: '9f4c8a10-6b2e-4f1a-9d31-cc82e7a109b4',
        tlsEnabled: true,
        realityEnabled: true,
        realityPublicKey: 'DemoKey',
      );

      final config = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'hk0001',
        options: const CompilerOptions(
          inboundMode: InboundMode.tun,
          routingMode: RoutingMode.rule,
          fakeIpEnabled: true,
        ),
      );

      final inbounds = config['inbounds'] as List<dynamic>;
      expect(inbounds.any((i) => (i as Map)['type'] == 'tun'), isTrue);

      final dns = config['dns'] as Map<String, dynamic>;
      final servers = dns['servers'] as List<dynamic>;
      expect(servers.any((s) => (s as Map)['type'] == 'fakeip'), isTrue);

      final route = config['route'] as Map<String, dynamic>;
      expect(route['final'], 'PROXY');
    });

    test('SOCKS5 与 HTTPS 代理应正确编译 username/password 与 tls 字段', () {
      const socksNode = ProxyNode(
        id: 'sk1',
        name: '美国SOCKS5',
        regionCode: 'US',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '198.51.100.10',
        serverPort: 1080,
        uuid: 'alice',
        password: 's3cr3t:pw',
      );
      const httpsNode = ProxyNode(
        id: 'ht1',
        name: '日本HTTPS',
        regionCode: 'JP',
        protocol: ProxyProtocol.http,
        protocolBadge: 'HTTPS',
        server: 'jp-proxy.net',
        serverPort: 8443,
        uuid: 'bob',
        password: 'pw2',
        tlsEnabled: true,
        sni: 'jp-proxy.net',
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [socksNode, httpsNode],
        selectedNodeId: 'sk1',
        options: const CompilerOptions(),
      );
      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final sk = outbounds.firstWhere((o) => o['tag'] == '美国SOCKS5');
      expect(sk['type'], 'socks');
      expect(sk['username'], 'alice');
      expect(sk['password'], 's3cr3t:pw');
      expect(sk.containsKey('tls'), isFalse);

      final ht = outbounds.firstWhere((o) => o['tag'] == '日本HTTPS');
      expect(ht['type'], 'http');
      expect(ht['username'], 'bob');
      expect(ht['password'], 'pw2');
      expect((ht['tls'] as Map)['enabled'], isTrue);
    });

    test('Android 平台编译应禁用 tun-in 与内部 fakeip，仅保留 mixed-in 并关闭 auto_detect_interface', () {
      const node = ProxyNode(
        id: 'and1',
        name: '香港节点',
        regionCode: 'HK',
        protocol: ProxyProtocol.vless,
        protocolBadge: 'VLESS · Reality',
        server: 'hk.example.net',
        serverPort: 443,
        uuid: '9f4c8a10-6b2e-4f1a-9d31-cc82e7a109b4',
        tlsEnabled: true,
        realityEnabled: true,
        realityPublicKey: 'bmXOC-F1FxEMF9dyiK2H5_1SUtzH0JuVo51h2wPfgyo',
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'and1',
        options: const CompilerOptions(
          inboundMode: InboundMode.tun,
          isMobilePlatform: true,
          isAndroidPlatform: true,
          fakeIpEnabled: true,
        ),
      );

      final inbounds = (cfg['inbounds'] as List).cast<Map<String, dynamic>>();
      expect(inbounds.any((i) => i['type'] == 'tun'), isFalse);
      expect(inbounds.any((i) => i['type'] == 'mixed' && i['listen_port'] == 7890), isTrue);

      final dns = cfg['dns'] as Map<String, dynamic>;
      final servers = (dns['servers'] as List).cast<Map<String, dynamic>>();
      expect(servers.any((s) => s['type'] == 'fakeip'), isFalse);

      final route = cfg['route'] as Map<String, dynamic>;
      expect(route['auto_detect_interface'], isFalse);
    });

    test('ProxyChain 更新与节点指纹匹配应在编辑节点后正确编译 detour', () {
      const n1 = ProxyNode(
        id: 'n1',
        name: '前置节点',
        regionCode: 'HK',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'hk1.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );
      const n2Edited = ProxyNode(
        id: 'n2',
        name: '美国住宅-已编辑',
        regionCode: 'US',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '203.0.113.55',
        serverPort: 1088,
        uuid: 'user1',
        password: 'pw1',
      );
      final c = const ProxyChain(
        id: 'c1',
        name: '旧名称',
        frontNodeId: 'n1',
        frontKey: '',
        landingNodeId: 'n2',
        landingKey: '',
      ).copyWith(
        name: '新链名称',
        landingKey: ProxyChain.nodeKey(n2Edited),
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [n1, n2Edited],
        selectedNodeId: 'c1',
        options: const CompilerOptions(),
        chains: [c],
      );
      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final chained = outbounds.firstWhere((o) => o['tag'] == '⛓ 新链名称');
      expect(chained['server'], '203.0.113.55');
      expect(chained['server_port'], 1088);
      expect(chained['username'], 'user1');
      expect(chained['detour'], '前置节点');
    });

    test('开启自动最低延迟且默认全部线路时，AUTO-LOWEST 应包含全部真实节点与链式代理且 PROXY 默认指向 AUTO-LOWEST', () {
      const n1 = ProxyNode(
        id: 'n1',
        name: '日本节点',
        regionCode: 'JP',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'jp.test.net',
        serverPort: 443,
        password: 'pw1',
        tlsEnabled: true,
      );
      const n2 = ProxyNode(
        id: 'n2',
        name: '新加坡节点',
        regionCode: 'SG',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '203.0.113.10',
        serverPort: 1080,
      );
      const chain = ProxyChain(
        id: 'ch1',
        name: '日转新',
        frontNodeId: 'n1',
        frontKey: '',
        landingNodeId: 'n2',
        landingKey: '',
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [n1, n2],
        selectedNodeId: 'n1',
        chains: const [chain],
        options: const CompilerOptions(
          autoSelectLowestLatency: true,
          autoSelectAllLines: true,
        ),
      );

      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final proxy = outbounds.firstWhere((o) => o['tag'] == 'PROXY');
      expect(proxy['default'], 'AUTO-LOWEST');
      expect((proxy['outbounds'] as List).first, 'AUTO-LOWEST');

      final autoLowest = outbounds.firstWhere((o) => o['tag'] == 'AUTO-LOWEST');
      expect(autoLowest['type'], 'urltest');
      expect(autoLowest['outbounds'], ['日本节点', '新加坡节点', '⛓ 日转新']);
    });

    test('自定义候选线路池时，AUTO-LOWEST 应仅包含所选节点与链式代理且 AUTO-BEST 保持无环', () {
      const n1 = ProxyNode(
        id: 'n1',
        name: '香港中转',
        regionCode: 'HK',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'hk.test.net',
        serverPort: 443,
        password: 'pw1',
        tlsEnabled: true,
      );
      const n2 = ProxyNode(
        id: 'n2',
        name: '美国落地',
        regionCode: 'US',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '203.0.113.20',
        serverPort: 1080,
      );
      const chainAutoFront = ProxyChain(
        id: 'ch_auto',
        name: '选优转美',
        frontNodeId: ProxyChain.autoBestId,
        frontKey: '',
        landingNodeId: 'n2',
        landingKey: '',
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [n1, n2],
        selectedNodeId: 'n1',
        chains: const [chainAutoFront],
        options: const CompilerOptions(
          autoSelectLowestLatency: true,
          autoSelectAllLines: false,
          autoSelectLineIds: ['n2', 'ch_auto'],
        ),
      );

      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final autoLowest = outbounds.firstWhere((o) => o['tag'] == 'AUTO-LOWEST');
      expect(autoLowest['outbounds'], ['美国落地', '⛓ 选优转美']);

      final autoBest = outbounds.firstWhere((o) => o['tag'] == 'AUTO-BEST');
      expect(autoBest['outbounds'], ['香港中转', '美国落地']);
    });

    test('自定义候选线路为空或均失效时，AUTO-LOWEST 应安全回退至全部真实节点', () {
      const n1 = ProxyNode(
        id: 'n1',
        name: '韩国节点',
        regionCode: 'KR',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'kr.test.net',
        serverPort: 443,
        password: 'pw1',
        tlsEnabled: true,
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [n1],
        selectedNodeId: 'n1',
        options: const CompilerOptions(
          autoSelectLowestLatency: false,
          autoSelectAllLines: false,
          autoSelectLineIds: ['deleted_node_id'],
        ),
      );

      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final proxy = outbounds.firstWhere((o) => o['tag'] == 'PROXY');
      expect(proxy['default'], '韩国节点');

      final autoLowest = outbounds.firstWhere((o) => o['tag'] == 'AUTO-LOWEST');
      expect(autoLowest['outbounds'], ['韩国节点']);
    });

    test('吞吐优化：桌面 TUN MTU 应为 1500、SOCKS5 仅走 TCP 且代理规则拦截 QUIC', () {
      const socks = ProxyNode(
        id: 'sk_opt',
        name: '住宅SOCKS5',
        regionCode: 'US',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '203.0.113.88',
        serverPort: 1080,
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [socks],
        selectedNodeId: 'sk_opt',
        options: const CompilerOptions(
          inboundMode: InboundMode.tun,
          routingMode: RoutingMode.rule,
          isMobilePlatform: false,
          iosLowMemoryMode: false,
        ),
      );

      final inbounds = (cfg['inbounds'] as List).cast<Map<String, dynamic>>();
      final tun = inbounds.firstWhere((i) => i['type'] == 'tun');
      expect(tun['mtu'], 1500);

      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final sk = outbounds.firstWhere((o) => o['tag'] == '住宅SOCKS5');
      expect(sk['version'], '5');
      expect(sk['network'], 'tcp');

      final route = cfg['route'] as Map<String, dynamic>;
      final rules = (route['rules'] as List).cast<Map<String, dynamic>>();
      final cnIdx = rules.indexWhere((r) => r['outbound'] == 'DIRECT' && r['rule_set'] != null);
      final quicRejectIdx = rules.lastIndexWhere((r) => r['protocol'] == 'quic' && r['action'] == 'reject');
      expect(cnIdx, greaterThanOrEqualTo(0));
      expect(quicRejectIdx, greaterThan(cnIdx));

      final globalCfg = SingBoxConfigCompiler.compileMap(
        nodes: const [socks],
        selectedNodeId: 'sk_opt',
        options: const CompilerOptions(routingMode: RoutingMode.global),
      );
      final globalRules = ((globalCfg['route'] as Map)['rules'] as List).cast<Map<String, dynamic>>();
      final globalQuicIdx =
          globalRules.indexWhere((r) => r['clash_mode'] == 'global' && r['protocol'] == 'quic' && r['action'] == 'reject');
      final globalProxyIdx = globalRules.indexWhere((r) => r['clash_mode'] == 'global' && r['outbound'] == 'PROXY');
      expect(globalQuicIdx, greaterThanOrEqualTo(0));
      expect(globalQuicIdx, lessThan(globalProxyIdx));
    });

    test('macOS 平台开启 TUN 时应省略 interface_name 由内核自动分配 utunX', () {
      const node = ProxyNode(
        id: 'mac_tun',
        name: '香港节点',
        regionCode: 'HK',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'hk.test.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'mac_tun',
        options: const CompilerOptions(
          inboundMode: InboundMode.tun,
          isMacOsPlatform: true,
        ),
      );

      final inbounds = (cfg['inbounds'] as List).cast<Map<String, dynamic>>();
      final tun = inbounds.firstWhere((i) => i['type'] == 'tun');
      expect(tun.containsKey('interface_name'), isFalse);
      expect(tun['mtu'], 1500);
      expect(tun['strict_route'], isFalse);
      expect(tun['address'], ['172.19.0.1/30']);

      final route = cfg['route'] as Map<String, dynamic>;
      final rules = (route['rules'] as List).cast<Map<String, dynamic>>();
      expect(rules.any((r) => r.containsKey('ip_is_private')), isFalse);
      final lanRule = rules.firstWhere((r) => r.containsKey('ip_cidr') && r['outbound'] == 'DIRECT');
      final cidrs = (lanRule['ip_cidr'] as List).cast<String>();
      expect(cidrs.contains('192.168.0.0/16'), isTrue);
      expect(cidrs.contains('198.18.0.0/15'), isFalse);
    });

    test('默认应关闭 geosite-ads 避免误杀、直连 DNS 为 UDP 且内置 speedtest.cn Fake-IP 跳过白名单', () {
      const node = ProxyNode(
        id: 'n_dns',
        name: '日本节点',
        regionCode: 'JP',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'jp.test.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );

      final defaultCfg = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'n_dns',
        options: const CompilerOptions(
          inboundMode: InboundMode.tun,
          routingMode: RoutingMode.rule,
          fakeIpEnabled: true,
        ),
      );

      final dns = defaultCfg['dns'] as Map<String, dynamic>;
      final dnsServers = (dns['servers'] as List).cast<Map<String, dynamic>>();
      final directDns = dnsServers.firstWhere((s) => s['tag'] == 'dns-direct');
      expect(directDns['type'], 'udp');
      expect(directDns['server'], '223.5.5.5');

      final dnsRules = (dns['rules'] as List).cast<Map<String, dynamic>>();
      expect(dnsRules.any((r) => r['rule_set'] == 'geosite-ads'), isFalse);
      expect(
        dnsRules.any(
          (r) =>
              r['server'] == 'dns-direct' &&
              ((r['domain_suffix'] as List?)?.contains('cn') ?? false),
        ),
        isTrue,
      );
      expect(
        dnsRules.any(
          (r) =>
              r['server'] == 'dns-direct' &&
              ((r['domain_suffix'] as List?)?.contains('speedtest.cn') ?? false),
        ),
        isTrue,
      );

      final route = defaultCfg['route'] as Map<String, dynamic>;
      final routeRules = (route['rules'] as List).cast<Map<String, dynamic>>();
      expect(routeRules.any((r) => r['rule_set'] == 'geosite-ads'), isFalse);
      final ruleSets = (route['rule_set'] as List).cast<Map<String, dynamic>>();
      expect(ruleSets.any((rs) => rs['tag'] == 'geosite-ads'), isFalse);

      final adsEnabledCfg = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'n_dns',
        options: const CompilerOptions(blockAdsEnabled: true),
      );
      final adsRoute = adsEnabledCfg['route'] as Map<String, dynamic>;
      final adsRuleSets = (adsRoute['rule_set'] as List).cast<Map<String, dynamic>>();
      expect(adsRuleSets.any((rs) => rs['tag'] == 'geosite-ads'), isTrue);
    });

    test('AUTO-LOWEST 与 AUTO-BEST 应使用非 Google 的 Apple Captive 探测地址', () {
      const node = ProxyNode(
        id: 'n_url',
        name: '新加坡专线',
        regionCode: 'SG',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'sg.test.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'n_url',
        options: const CompilerOptions(),
      );
      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final autoLowest = outbounds.firstWhere((o) => o['tag'] == 'AUTO-LOWEST');
      final autoBest = outbounds.firstWhere((o) => o['tag'] == 'AUTO-BEST');
      expect(autoLowest['url'], 'http://captive.apple.com/hotspot-detect.html');
      expect(autoLowest['tolerance'], 80);
      expect(autoLowest['interrupt_exist_connections'], isFalse);
      expect(autoBest['url'], 'http://captive.apple.com/hotspot-detect.html');
    });

    test('preferIpv4Only 开关应正确控制 DNS 策略、Fake-IP 类型与桌面 TUN IPv6 地址', () {
      const node = ProxyNode(
        id: 'n_v4',
        name: '日本节点',
        regionCode: 'JP',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'jp.test.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );

      final v4OnlyCfg = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'n_v4',
        options: const CompilerOptions(
          inboundMode: InboundMode.tun,
          fakeIpEnabled: true,
          preferIpv4Only: true,
        ),
      );
      final v4Dns = v4OnlyCfg['dns'] as Map<String, dynamic>;
      expect(v4Dns['strategy'], 'ipv4_only');
      final v4FakeServer = (v4Dns['servers'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((s) => s['tag'] == 'dns-fakeip');
      expect(v4FakeServer.containsKey('inet6_range'), isFalse);
      final v4FakeRule = (v4Dns['rules'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((r) => r['server'] == 'dns-fakeip' && r.containsKey('query_type'));
      expect(v4FakeRule['query_type'], ['A']);
      final v4Tun = (v4OnlyCfg['inbounds'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((i) => i['type'] == 'tun');
      expect(v4Tun['address'], ['172.19.0.1/30']);

      final dualCfg = SingBoxConfigCompiler.compileMap(
        nodes: const [node],
        selectedNodeId: 'n_v4',
        options: const CompilerOptions(
          inboundMode: InboundMode.tun,
          fakeIpEnabled: true,
          preferIpv4Only: false,
        ),
      );
      final dualDns = dualCfg['dns'] as Map<String, dynamic>;
      expect(dualDns['strategy'], 'prefer_ipv4');
      final dualFakeServer = (dualDns['servers'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((s) => s['tag'] == 'dns-fakeip');
      expect(dualFakeServer['inet6_range'], 'fc00::/18');
      final dualFakeRule = (dualDns['rules'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((r) => r['server'] == 'dns-fakeip' && r.containsKey('query_type'));
      expect(dualFakeRule['query_type'], ['A', 'AAAA']);
      final dualTun = (dualCfg['inbounds'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((i) => i['type'] == 'tun');
      expect(dualTun['address'], ['172.19.0.1/30', 'fdfe:dcba:9876::1/126']);
    });

    test('自定义规则指定干净链式代理出口时应编译到对应 chain Tag，失效时安全回退 PROXY', () {
      const front = ProxyNode(
        id: 'front_hk',
        name: '香港中转',
        regionCode: 'HK',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'hk.test.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );
      const land = ProxyNode(
        id: 'land_us',
        name: '美国住宅落地',
        regionCode: 'US',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '203.0.113.50',
        serverPort: 1080,
      );
      const chain = ProxyChain(
        id: 'chain_clean',
        name: '美国干净家宽',
        frontNodeId: 'front_hk',
        frontKey: '',
        landingNodeId: 'land_us',
        landingKey: '',
      );
      const googleRule = CustomRoutingRule(
        id: 'r1',
        matchType: 'domain_suffix',
        pattern: 'google.com',
        action: 'proxy',
        targetOutboundId: 'chain_clean',
        targetOutboundName: '⛓ 美国干净家宽',
      );
      const staleRule = CustomRoutingRule(
        id: 'r2',
        matchType: 'domain_suffix',
        pattern: 'openai.com',
        action: 'proxy',
        targetOutboundId: 'deleted_node_id',
        targetOutboundName: '已删节点',
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [front, land],
        selectedNodeId: 'front_hk',
        chains: const [chain],
        options: const CompilerOptions(
          customRules: [googleRule, staleRule],
        ),
      );
      final routeRules = ((cfg['route'] as Map)['rules'] as List).cast<Map<String, dynamic>>();
      final matchedGoogle = routeRules.firstWhere(
        (r) => (r['domain_suffix'] as List?)?.contains('google.com') ?? false,
      );
      expect(matchedGoogle['outbound'], '⛓ 美国干净家宽');

      final matchedOpenai = routeRules.firstWhere(
        (r) => (r['domain_suffix'] as List?)?.contains('openai.com') ?? false,
      );
      expect(matchedOpenai['outbound'], 'PROXY');
    });

    test('自定义规则应在 global/direct 模式下优先于 clash_mode，同步至 DNS 层并支持节点名称回退与输入清洗', () {
      const node = ProxyNode(
        id: 'new_us_id',
        name: '美国专线',
        regionCode: 'US',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'us.test.net',
        serverPort: 443,
        password: 'pw',
        tlsEnabled: true,
      );
      const chain = ProxyChain(
        id: 'new_chain_id',
        name: '美国干净家宽',
        frontNodeId: 'new_us_id',
        frontKey: '',
        landingNodeId: 'new_us_id',
        landingKey: '',
      );
      const directRule = CustomRoutingRule(
        id: 'r_dir',
        matchType: 'domain_suffix',
        pattern: 'https://Sub.Example.com/login',
        action: 'direct',
      );
      const proxyCnRule = CustomRoutingRule(
        id: 'r_prx',
        matchType: 'domain_suffix',
        pattern: '.test.cn',
        action: 'proxy',
        targetOutboundId: 'old_stale_id',
        targetOutboundName: '美国专线',
      );
      const blockRule = CustomRoutingRule(
        id: 'r_blk',
        matchType: 'domain_keyword',
        pattern: 'AdTracker',
        action: 'block',
      );
      const ipRule = CustomRoutingRule(
        id: 'r_ip',
        matchType: 'ip_cidr',
        pattern: '203.0.113.0/24',
        action: 'direct',
      );
      const procRule = CustomRoutingRule(
        id: 'r_proc',
        matchType: 'process_name',
        pattern: 'CustomApp.exe',
        action: 'direct',
      );

      for (final mode in [RoutingMode.global, RoutingMode.direct]) {
        final cfg = SingBoxConfigCompiler.compileMap(
          nodes: const [node],
          selectedNodeId: 'new_us_id',
          chains: const [chain],
          options: CompilerOptions(
            routingMode: mode,
            fakeIpEnabled: true,
            customRules: const [directRule, proxyCnRule, blockRule, ipRule, procRule],
          ),
        );

        final routeRules = ((cfg['route'] as Map)['rules'] as List).cast<Map<String, dynamic>>();
        final clashDirectIdx = routeRules.indexWhere((r) => r['clash_mode'] == 'direct');
        final clashGlobalIdx = routeRules.indexWhere((r) => r['clash_mode'] == 'global');

        final dirIdx = routeRules.indexWhere((r) => (r['domain_suffix'] as List?)?.contains('sub.example.com') ?? false);
        final prxIdx = routeRules.indexWhere((r) => (r['domain_suffix'] as List?)?.contains('test.cn') ?? false);
        final blkIdx = routeRules.indexWhere((r) => (r['domain_keyword'] as List?)?.contains('adtracker') ?? false);
        final ipIdx = routeRules.indexWhere((r) => (r['ip_cidr'] as List?)?.contains('203.0.113.0/24') ?? false);

        expect(dirIdx, greaterThanOrEqualTo(0));
        expect(dirIdx, lessThan(clashDirectIdx));
        expect(dirIdx, lessThan(clashGlobalIdx));
        expect(prxIdx, lessThan(clashDirectIdx));
        expect(routeRules[prxIdx]['outbound'], '美国专线');
        expect(blkIdx, lessThan(clashDirectIdx));
        expect(routeRules[blkIdx]['action'], 'reject');
        expect(ipIdx, lessThan(clashDirectIdx));

        final dnsRules = ((cfg['dns'] as Map)['rules'] as List).cast<Map<String, dynamic>>();
        final dnsClashDirectIdx = dnsRules.indexWhere((r) => r['clash_mode'] == 'direct');
        final dnsCnIdx = dnsRules.indexWhere((r) => (r['domain_suffix'] as List?)?.contains('cn') ?? false);
        final dnsDirIdx = dnsRules.indexWhere(
          (r) => ((r['domain_suffix'] as List?)?.contains('sub.example.com') ?? false) && r['server'] == 'dns-direct',
        );
        final dnsPrxFakeIpIdx = dnsRules.indexWhere(
          (r) => ((r['domain_suffix'] as List?)?.contains('test.cn') ?? false) && r['server'] == 'dns-fakeip',
        );
        final dnsPrxRemoteIdx = dnsRules.indexWhere(
          (r) => ((r['domain_suffix'] as List?)?.contains('test.cn') ?? false) && r['server'] == 'dns-remote',
        );
        final dnsBlkIdx = dnsRules.indexWhere(
          (r) => ((r['domain_keyword'] as List?)?.contains('adtracker') ?? false) && r['action'] == 'reject',
        );

        expect(dnsDirIdx, greaterThanOrEqualTo(0));
        expect(dnsDirIdx, lessThan(dnsClashDirectIdx));
        expect(dnsPrxFakeIpIdx, greaterThanOrEqualTo(0));
        expect(dnsPrxFakeIpIdx, lessThan(dnsCnIdx));
        expect(dnsPrxRemoteIdx, greaterThan(dnsPrxFakeIpIdx));
        expect(dnsPrxRemoteIdx, lessThan(dnsCnIdx));
        expect(dnsBlkIdx, greaterThanOrEqualTo(0));
        expect(dnsBlkIdx, lessThan(dnsClashDirectIdx));
        expect(dnsRules.any((r) => (r['ip_cidr'] as List?)?.contains('203.0.113.0/24') ?? false), isFalse);
        expect(dnsRules.any((r) => (r['process_name'] as List?)?.contains('CustomApp.exe') ?? false), isFalse);
      }

      expect(SingBoxConfigCompiler.normalizeRulePattern('domain_suffix', '*.Foo.Bar.com:443/path'), 'foo.bar.com');
    });

    test('TCP 出站应统一注入 sing-box 1.12 兼容的 connect_timeout 参数', () {
      const vless = ProxyNode(
        id: 'n_vless_ka',
        name: '首尔中转',
        regionCode: 'KR',
        protocol: ProxyProtocol.vless,
        protocolBadge: 'VLESS',
        server: 'kr.test.net',
        serverPort: 443,
        uuid: '12345678-1234-1234-1234-1234567890ab',
        tlsEnabled: true,
      );
      const socks = ProxyNode(
        id: 'n_socks_ka',
        name: '华盛顿落地',
        regionCode: 'US',
        protocol: ProxyProtocol.socks,
        protocolBadge: 'SOCKS5',
        server: '203.0.113.10',
        serverPort: 1080,
      );

      final cfg = SingBoxConfigCompiler.compileMap(
        nodes: const [vless, socks],
        selectedNodeId: 'n_vless_ka',
        options: const CompilerOptions(),
      );
      final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
      final vlessOut = outbounds.firstWhere((o) => o['type'] == 'vless');
      final socksOut = outbounds.firstWhere((o) => o['type'] == 'socks');
      expect(vlessOut['connect_timeout'], '10s');
      expect(socksOut['connect_timeout'], '10s');
      expect(vlessOut.containsKey('tcp_keep_alive'), isFalse);
      expect(socksOut.containsKey('tcp_keep_alive'), isFalse);
    });
  });

  group('CoreEngineBridge 端口探测与日志清理测试', () {
    test('stripAnsiCodes 应正确清理终端 ANSI 颜色控制符', () {
      const raw = '\x1B[31mFATAL\x1B[0m[0000] listen tcp 127.0.0.1:7890: bind: address already in use';
      expect(
        CoreEngineBridge.stripAnsiCodes(raw),
        'FATAL[0000] listen tcp 127.0.0.1:7890: bind: address already in use',
      );
    });

    test('findAvailablePort 当首选端口被占用时应自动跳过并找到空闲端口', () async {
      final blocker = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0, shared: false);
      try {
        final occupiedPort = blocker.port;
        expect(await CoreEngineBridge.isLoopbackPortAvailable(occupiedPort), isFalse);
        final resolved = await CoreEngineBridge.findAvailablePort(occupiedPort);
        expect(resolved, isNot(occupiedPort));
        expect(await CoreEngineBridge.isLoopbackPortAvailable(resolved), isTrue);
      } finally {
        await blocker.close();
      }
    });

    test('waitUntilPortListening 应准确区分已监听端口与未监听端口', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0, shared: false);
      final listeningPort = server.port;
      try {
        expect(
          await CoreEngineBridge.waitUntilPortListening(
            listeningPort,
            timeout: const Duration(milliseconds: 500),
          ),
          isTrue,
        );
      } finally {
        await server.close();
      }

      expect(
        await CoreEngineBridge.waitUntilPortListening(
          listeningPort,
          timeout: const Duration(milliseconds: 300),
        ),
        isFalse,
      );
    });

    test('macOS TUN setuid 权限校验与 AppleScript 转义应正确解析', () {
      expect(CoreEngineBridge.isMacOsStatRootSetuid('0 104755'), isTrue);
      expect(CoreEngineBridge.isMacOsStatRootSetuid('0 104555'), isTrue);
      expect(CoreEngineBridge.isMacOsStatRootSetuid('501 100755'), isFalse);
      expect(CoreEngineBridge.isMacOsStatRootSetuid('0 100755'), isFalse);
      expect(CoreEngineBridge.isMacOsStatRootSetuid('invalid'), isFalse);

      expect(
        CoreEngineBridge.escapeShellSingleQuote("/Users/a b/c'd/sing-box-tun"),
        "'/Users/a b/c'\\''d/sing-box-tun'",
      );
      expect(
        CoreEngineBridge.escapeAppleScriptDoubleQuote(r'chown "root" \test'),
        r'chown \"root\" \\test',
      );
    });
  });

  group('ClashApiClient 实时延迟回退与叶子节点穿透测试', () {
    test('resolveActiveLeafOutboundTag 应穿透 PROXY -> AUTO-LOWEST 并返回具体节点', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final path = Uri.decodeComponent(req.uri.path);
        req.response.headers.contentType = ContentType.json;
        if (path == '/proxies/PROXY') {
          req.response.write(jsonEncode({'now': 'AUTO-LOWEST'}));
        } else if (path == '/proxies/AUTO-LOWEST') {
          req.response.write(jsonEncode({'now': '香港专线'}));
        } else {
          req.response.write(jsonEncode({'type': 'VLESS'}));
        }
        await req.response.close();
      });

      try {
        final client = ClashApiClient(port: server.port);
        final leaf = await client.resolveActiveLeafOutboundTag('PROXY');
        expect(leaf, '香港专线');
      } finally {
        await server.close(force: true);
      }
    });

    test('testNodeUrlDelayWithFallback 首个端点失败时应自动回退下一端点', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final testUrl = req.uri.queryParameters['url'] ?? '';
        if (testUrl.contains('gstatic')) {
          req.response.statusCode = 504;
        } else {
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'delay': 128}));
        }
        await req.response.close();
      });

      try {
        final client = ClashApiClient(port: server.port);
        final delay = await client.testNodeUrlDelayWithFallback(
          '香港专线',
          urls: const [
            'https://www.gstatic.com/generate_204',
            'https://www.youtube.com/generate_204',
          ],
        );
        expect(delay, 128);
      } finally {
        await server.close(force: true);
      }
    });

    test('probeLatencyViaLocalProxy 应能通过本地 HTTP 代理探测 204 并返回有效耗时', () async {
      final mockProxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      mockProxy.listen((req) async {
        req.response.statusCode = 204;
        await req.response.close();
      });

      try {
        final delay = await ClashApiClient.probeLatencyViaLocalProxy(
          proxyPort: mockProxy.port,
          urls: const ['http://cp.cloudflare.com/generate_204'],
          timeoutMs: 3000,
        );
        expect(delay, greaterThan(0));
      } finally {
        await mockProxy.close(force: true);
      }
    });
  });

  group('AppController 状态记忆恢复测试', () {
    test('resolveRestoredSelectedId 应优先恢复上次选中的节点或链式代理，并支持节点指纹匹配回退', () {
      const n1 = ProxyNode(
        id: 'n1',
        name: '香港专线',
        regionCode: 'HK',
        protocol: ProxyProtocol.vless,
        protocolBadge: 'VLESS',
        server: 'hk.test.net',
        serverPort: 443,
      );
      const n2NewId = ProxyNode(
        id: 'sub1_99',
        name: '日本专线',
        regionCode: 'JP',
        protocol: ProxyProtocol.trojan,
        protocolBadge: 'Trojan',
        server: 'jp.test.net',
        serverPort: 443,
      );
      const chain1 = ProxyChain(
        id: 'chain_1',
        name: '港转日',
        frontNodeId: 'n1',
        frontKey: '',
        landingNodeId: 'sub1_99',
        landingKey: '',
      );

      // 1. 精确匹配上次选中的普通节点
      expect(
        AppController.resolveRestoredSelectedId(
          nodes: const [n1, n2NewId],
          chains: const [chain1],
          savedNodeId: 'sub1_99',
        ),
        'sub1_99',
      );

      // 2. 精确匹配上次选中的链式代理
      expect(
        AppController.resolveRestoredSelectedId(
          nodes: const [n1, n2NewId],
          chains: const [chain1],
          savedNodeId: 'chain_1',
        ),
        'chain_1',
      );

      // 3. 原节点 ID 变化时按指纹兜底匹配
      expect(
        AppController.resolveRestoredSelectedId(
          nodes: const [n1, n2NewId],
          chains: const [chain1],
          savedNodeId: 'old_sub_id',
          savedNodeKey: ProxyChain.nodeKey(n2NewId),
        ),
        'sub1_99',
      );

      // 4. 均不存在时安全回退首个节点
      expect(
        AppController.resolveRestoredSelectedId(
          nodes: const [n1, n2NewId],
          chains: const [chain1],
          savedNodeId: 'non_existent',
          savedNodeKey: '',
        ),
        'n1',
      );
    });

    test('resolveInitialExperienceMode 应记忆上次模式并兼容老版本历史配置', () {
      // 1. 显式保存过的模式优先级最高
      expect(
        AppController.resolveInitialExperienceMode(
          savedModeName: 'expert',
          hasLegacyAdvancedConfig: false,
        ),
        UserExperienceMode.expert,
      );
      expect(
        AppController.resolveInitialExperienceMode(
          savedModeName: 'beginner',
          hasLegacyAdvancedConfig: true,
        ),
        UserExperienceMode.beginner,
      );

      // 2. 老版本升级无此字段时，若已使用 TUN / 自定义规则 / 链式代理，自动保留大佬模式
      expect(
        AppController.resolveInitialExperienceMode(
          savedModeName: null,
          hasLegacyAdvancedConfig: true,
        ),
        UserExperienceMode.expert,
      );

      // 3. 新用户或未配置高级参数时默认进入小白极简模式
      expect(
        AppController.resolveInitialExperienceMode(
          savedModeName: null,
          hasLegacyAdvancedConfig: false,
        ),
        UserExperienceMode.beginner,
      );
    });
  });
}
