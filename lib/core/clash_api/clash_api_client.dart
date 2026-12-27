import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models/proxy_models.dart';

/// 对接 sing-box 内置 experimental.clash_api 控制端
/// 提供：
/// 1. 实时毫秒级上下行吞吐流 (/traffic WebSocket)
/// 2. 活跃连接监控与一键断开 (/connections)
/// 3. 无感热切换节点而无需重启虚拟网卡 (PUT /proxies/PROXY)
/// 4. 真连接端到端 HTTP 204 延迟测试 (GET /proxies/{tag}/delay)
class ClashApiClient {
  static final http.Client _httpClient = http.Client();

  final int port;
  final String secret;

  const ClashApiClient({
    this.port = 19090,
    this.secret = 'catchme-local-secret',
  });

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $secret',
        'Content-Type': 'application/json',
      };

  String get _httpBase => 'http://127.0.0.1:$port';
  String get _wsBase => 'ws://127.0.0.1:$port';

  /// 订阅实时上下行速率 (单位: Bytes/s)
  Stream<({int upBytesPerSec, int downBytesPerSec})> watchTraffic() {
    final uri = Uri.parse('$_wsBase/traffic?token=${Uri.encodeComponent(secret)}');
    final channel = WebSocketChannel.connect(uri);
    StreamSubscription<dynamic>? sub;
    late final StreamController<({int upBytesPerSec, int downBytesPerSec})> controller;
    controller = StreamController(
      onListen: () {
        sub = channel.stream.listen(
          (event) {
            try {
              final data = jsonDecode(event.toString()) as Map<String, dynamic>;
              controller.add((
                upBytesPerSec: (data['up'] as num?)?.toInt() ?? 0,
                downBytesPerSec: (data['down'] as num?)?.toInt() ?? 0,
              ));
            } catch (_) {}
          },
          onError: (Object err, StackTrace st) {
            if (!controller.isClosed) controller.addError(err, st);
          },
          onDone: () {
            if (!controller.isClosed) unawaited(controller.close());
          },
        );
      },
      onCancel: () async {
        await sub?.cancel();
        unawaited(channel.sink.close());
      },
    );
    return controller.stream;
  }

  /// 热切换当前选中的代理节点
  Future<bool> selectOutbound({
    required String groupTag,
    required String outboundTag,
  }) async {
    try {
      final url = Uri.parse('$_httpBase/proxies/${Uri.encodeComponent(groupTag)}');
      final res = await _httpClient
          .put(
            url,
            headers: _headers,
            body: jsonEncode({'name': outboundTag}),
          )
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 204 || res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// 动态热切换路由分流模式 (rule / global / direct)
  Future<bool> updateRoutingMode(RoutingMode mode) async {
    try {
      final url = Uri.parse('$_httpBase/configs');
      final res = await _httpClient
          .patch(
            url,
            headers: _headers,
            body: jsonEncode({'mode': mode.name}),
          )
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 204 || res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static const List<String> defaultTestUrls = [
    'http://captive.apple.com/hotspot-detect.html',
    'http://cp.cloudflare.com/generate_204',
    'https://www.gstatic.com/generate_204',
  ];

  /// 通过本机代理端口（127.0.0.1:mixedPort）直连探测真实网页首包延迟（绕开节点名转义问题并贴近真实上网体验）
  static Future<int> probeLatencyViaLocalProxy({
    required int proxyPort,
    int timeoutMs = 4500,
    List<String> urls = defaultTestUrls,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = Duration(milliseconds: timeoutMs)
      ..findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
    try {
      for (final rawUrl in urls) {
        try {
          final sw = Stopwatch()..start();
          final req = await client.getUrl(Uri.parse(rawUrl)).timeout(Duration(milliseconds: timeoutMs));
          req.followRedirects = false;
          final res = await req.close().timeout(Duration(milliseconds: timeoutMs));
          await res.drain<void>().timeout(Duration(milliseconds: timeoutMs));
          sw.stop();
          if (res.statusCode >= 200 && res.statusCode < 400) {
            return sw.elapsedMilliseconds.clamp(1, 99999);
          }
        } catch (_) {}
      }
      return -1;
    } finally {
      client.close(force: true);
    }
  }

  /// 单节点真连接 URL-Test 延迟测速 (返回毫秒数，超时失败返回 -1)
  Future<int> testNodeUrlDelay(
    String outboundTag, {
    String testUrl = 'http://captive.apple.com/hotspot-detect.html',
    int timeoutMs = 5500,
  }) async {
    try {
      final uri = Uri.parse(
        '$_httpBase/proxies/${Uri.encodeComponent(outboundTag)}/delay'
        '?url=${Uri.encodeComponent(testUrl)}&timeout=$timeoutMs',
      );
      final res = await _httpClient.get(uri, headers: _headers).timeout(
            Duration(milliseconds: timeoutMs + 500),
          );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return (body['delay'] as num?)?.toInt() ?? -1;
      }
      return -1;
    } catch (_) {
      return -1;
    }
  }

  /// 多端点回退 URL-Test：任一轻量 204 端点测通即返回毫秒数，降低单站抖动引起的误判 Timeout
  Future<int> testNodeUrlDelayWithFallback(
    String outboundTag, {
    int timeoutMs = 5500,
    List<String> urls = defaultTestUrls,
  }) async {
    for (final url in urls) {
      final delay = await testNodeUrlDelay(
        outboundTag,
        testUrl: url,
        timeoutMs: timeoutMs,
      );
      if (delay > 0) return delay;
    }
    return -1;
  }

  /// 逐层穿透策略组（PROXY -> AUTO-LOWEST -> 实际节点），获取当前真实激活的叶子出站 Tag
  Future<String?> resolveActiveLeafOutboundTag(
    String groupTag, {
    int maxDepth = 4,
  }) async {
    String current = groupTag;
    final Set<String> visited = {};
    for (int i = 0; i < maxDepth; i++) {
      if (!visited.add(current)) break;
      final next = await fetchGroupCurrentOutbound(current);
      if (next == null || next.isEmpty || next == current) {
        return i == 0 ? null : current;
      }
      current = next;
    }
    return current;
  }

  /// 查询策略组当前选中的出站节点 Tag (如 AUTO-LOWEST 选出的最低延迟线路)
  Future<String?> fetchGroupCurrentOutbound(String groupTag) async {
    try {
      final url = Uri.parse('$_httpBase/proxies/${Uri.encodeComponent(groupTag)}');
      final res = await _httpClient.get(url, headers: _headers).timeout(const Duration(seconds: 2));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final now = (body['now'] ?? '').toString().trim();
      return now.isNotEmpty ? now : null;
    } catch (_) {
      return null;
    }
  }

  /// 拉取当前活跃连接列表
  Future<List<ActiveConnectionItem>> fetchActiveConnections() async {
    try {
      final res = await _httpClient
          .get(Uri.parse('$_httpBase/connections'), headers: _headers)
          .timeout(const Duration(seconds: 2));
      if (res.statusCode != 200) return const [];
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final list = body['connections'] as List<dynamic>? ?? const [];
      return list.map((item) {
        final m = item as Map<String, dynamic>;
        final meta = m['metadata'] as Map<String, dynamic>? ?? const {};
        final host = (meta['host']?.toString().isNotEmpty == true)
            ? meta['host'].toString()
            : (meta['destinationIP'] ?? 'unknown').toString();
        final port = meta['destinationPort']?.toString() ?? '443';
        final chains = (m['chains'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList();
        final primaryChain = chains.isNotEmpty ? chains.first : 'DIRECT';
        final lowerChain = primaryChain.toLowerCase();
        final category = lowerChain.contains('direct')
            ? 'direct'
            : (lowerChain.contains('block') || lowerChain.contains('reject') ? 'reject' : 'proxy');
        return ActiveConnectionItem(
          id: m['id']?.toString() ?? '',
          targetHost: '$host:$port',
          processName: (meta['processPath'] ?? meta['process'] ?? 'System').toString().split(RegExp(r'[\\/]')).last,
          networkType: (meta['network'] ?? 'tcp').toString().toUpperCase(),
          matchedRule: '${m['rule'] ?? 'Match'} ${m['rulePayload'] ?? ''}'.trim(),
          outboundChain: primaryChain,
          chainCategory: category,
          downloadBytes: (m['download'] as num?)?.toInt() ?? 0,
          uploadBytes: (m['upload'] as num?)?.toInt() ?? 0,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  /// 一键断开全部活跃长连接（切节点或切分流模式后清理旧隧道）
  Future<void> closeAllConnections() async {
    try {
      await _httpClient
          .delete(Uri.parse('$_httpBase/connections'), headers: _headers)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
}
