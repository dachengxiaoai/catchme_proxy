import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:catchme_proxy/core/config_compiler/singbox_config_compiler.dart';
import 'package:catchme_proxy/core/models/proxy_models.dart';
import 'package:catchme_proxy/core/parser/unified_profile_parser.dart';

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
  });
}
