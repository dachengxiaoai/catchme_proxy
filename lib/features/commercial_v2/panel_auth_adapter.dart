import 'dart:convert';
import 'package:http/http.dart' as http;

/// V2 商业化面板套餐模型
class CommercialPlanItem {
  final String id;
  final String name;
  final String priceDisplay;
  final String billingUnit;
  final String trafficQuota;
  final List<String> features;
  final bool recommended;

  const CommercialPlanItem({
    required this.id,
    required this.name,
    required this.priceDisplay,
    required this.billingUnit,
    required this.trafficQuota,
    required this.features,
    this.recommended = false,
  });
}

/// 面板登录与订阅拉取抽象契约
/// - Phase 1 (V1 纯工具态) 默认使用 [StandaloneGuestAuthAdapter]，零登录打扰
/// - Phase 2 (V2 商业化态) 切换为 [V2BoardXboardAuthAdapter]，无缝对接主流机场面板
abstract class PanelAuthAdapter {
  Future<String?> login({required String email, required String password});
  Future<String?> fetchManagedSubscribeUrl(String authToken);
  Future<List<CommercialPlanItem>> fetchPlans();
}

class StandaloneGuestAuthAdapter implements PanelAuthAdapter {
  const StandaloneGuestAuthAdapter();

  @override
  Future<String?> login({required String email, required String password}) async => null;

  @override
  Future<String?> fetchManagedSubscribeUrl(String authToken) async => null;

  @override
  Future<List<CommercialPlanItem>> fetchPlans() async => const [
        CommercialPlanItem(
          id: 'air_monthly',
          name: 'Air 轻量畅游版',
          priceDisplay: '¥18',
          billingUnit: '/ 月',
          trafficQuota: '150 GB IEPL 高速流量',
          features: ['全协议高速节点池', '解锁主流 AI 与流媒体', '同时在线 3 台终端'],
        ),
        CommercialPlanItem(
          id: 'pro_monthly',
          name: 'Pro 旗舰专线版',
          priceDisplay: '¥32',
          billingUnit: '/ 月',
          trafficQuota: '500 GB 金融级低延迟专线',
          features: ['香港/日本/美国原生住宅 IP', '4K/8K 晚高峰零丢包', '同时在线 6 台终端'],
          recommended: true,
        ),
        CommercialPlanItem(
          id: 'max_onetime',
          name: 'Max 永久按量包',
          priceDisplay: '¥78',
          billingUnit: '/ 不限时',
          trafficQuota: '360 GB 永不过期流量',
          features: ['适合开发者与轻量办公', '全节点通用不限速', '支持随时叠加流量包'],
        ),
      ];
}

/// 标准 V2Board / Xboard API 对接实现（后期只需填入面板 BaseURL 即可商用）
class V2BoardXboardAuthAdapter implements PanelAuthAdapter {
  final String panelBaseUrl;

  const V2BoardXboardAuthAdapter({required this.panelBaseUrl});

  @override
  Future<String?> login({required String email, required String password}) async {
    final res = await http.post(
      Uri.parse('$panelBaseUrl/api/v1/passport/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return (data['data'] as Map<String, dynamic>?)?['auth_data']?.toString();
    }
    return null;
  }

  @override
  Future<String?> fetchManagedSubscribeUrl(String authToken) async {
    final res = await http.get(
      Uri.parse('$panelBaseUrl/api/v1/user/getSubscribe'),
      headers: {'Authorization': authToken},
    );
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return (data['data'] as Map<String, dynamic>?)?['subscribe_url']?.toString();
    }
    return null;
  }

  @override
  Future<List<CommercialPlanItem>> fetchPlans() async {
    return const StandaloneGuestAuthAdapter().fetchPlans();
  }
}
