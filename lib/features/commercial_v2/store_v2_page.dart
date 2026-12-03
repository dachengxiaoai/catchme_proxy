import 'package:flutter/material.dart';
import '../../app/theme/skin_tokens.dart';
import 'panel_auth_adapter.dart';

class StoreV2Page extends StatelessWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const StoreV2Page({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CommercialPlanItem>>(
      future: const StandaloneGuestAuthAdapter().fetchPlans(),
      builder: (context, snapshot) {
        final plans = snapshot.data ?? const [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'V2 商业化面板融合中心 (预留扩展视图)',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '架构已内置 V2BoardXboardAuthAdapter，后期填入面板域名即可直接启用账号登录、在线支付与官方加密节点下发',
              style: TextStyle(fontSize: 12, color: palette.textMuted),
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, constraints) {
                final threeCols = constraints.maxWidth >= 760;
                final cardWidth = threeCols ? (constraints.maxWidth - 24) / 3 : constraints.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: plans.map((plan) {
                    return SizedBox(
                      width: cardWidth,
                      child: GlassCard(
                        palette: palette,
                        highlighted: plan.recommended,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  plan.name,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                if (plan.recommended)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      gradient: palette.brandGradient,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      '推荐首选',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  plan.priceDisplay,
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                    color: palette.accentPrimary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(plan.billingUnit, style: TextStyle(fontSize: 12, color: palette.textMuted)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: palette.bgPrimary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                plan.trafficQuota,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            ...plan.features.map(
                              (f) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Icon(Icons.check_circle_rounded, size: 15, color: palette.success),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(f, style: TextStyle(fontSize: 12, color: palette.textMuted)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: palette.brandGradient,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ElevatedButton(
                                  onPressed: () => onShowToast('V2 模式将调用面板创建订单并拉起支付网关'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                    shadowColor: Colors.transparent,
                                  ),
                                  child: const Text(
                                    '立即订阅并自动下发节点',
                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        );
      },
    );
  }
}
