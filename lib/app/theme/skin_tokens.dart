import 'dart:ui';
import 'package:flutter/material.dart';
import '../../core/models/proxy_models.dart';

/// 旗舰级三套高定皮肤语义色板 (1:1 还原 UI v2.0 视觉质感)
class SkinPalette {
  final Color bgPrimary;
  final Color bgSecondary;
  final Color surfaceGlass;
  final Color surfaceSolid;
  final Color borderSubtle;
  final Color borderStrong;
  final Color textPrimary;
  final Color textMuted;
  final Color accentPrimary;
  final Color accentSecondary;
  final Color accentGlow;
  final Color success;
  final Color warning;
  final Color danger;
  final bool isLight;

  const SkinPalette({
    required this.bgPrimary,
    required this.bgSecondary,
    required this.surfaceGlass,
    required this.surfaceSolid,
    required this.borderSubtle,
    required this.borderStrong,
    required this.textPrimary,
    required this.textMuted,
    required this.accentPrimary,
    required this.accentSecondary,
    required this.accentGlow,
    required this.success,
    required this.warning,
    required this.danger,
    this.isLight = false,
  });

  LinearGradient get brandGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accentPrimary, accentSecondary],
      );

  static SkinPalette of(AppSkin skin) {
    switch (skin) {
      case AppSkin.aurora:
        return const SkinPalette(
          bgPrimary: Color(0xFF090D16),
          bgSecondary: Color(0xFF0F1624),
          surfaceGlass: Color(0xB8131B2E),
          surfaceSolid: Color(0xFF131B2E),
          borderSubtle: Color(0x1F94A3B8),
          borderStrong: Color(0x6138BDF8),
          textPrimary: Color(0xFFF1F5F9),
          textMuted: Color(0xFF8B9BB4),
          accentPrimary: Color(0xFF06B6D4),
          accentSecondary: Color(0xFF3B82F6),
          accentGlow: Color(0x5706B6D4),
          success: Color(0xFF10B981),
          warning: Color(0xFFF59E0B),
          danger: Color(0xFFF43F5E),
        );
      case AppSkin.glacier:
        return const SkinPalette(
          bgPrimary: Color(0xFFEEF3F9),
          bgSecondary: Color(0xFFE2EBF5),
          surfaceGlass: Color(0xD4FFFFFF),
          surfaceSolid: Color(0xFFFFFFFF),
          borderSubtle: Color(0x140F172A),
          borderStrong: Color(0x592563EB),
          textPrimary: Color(0xFF0F172A),
          textMuted: Color(0xFF64748B),
          accentPrimary: Color(0xFF2563EB),
          accentSecondary: Color(0xFF0EA5E9),
          accentGlow: Color(0x382563EB),
          success: Color(0xFF059669),
          warning: Color(0xFFD97706),
          danger: Color(0xFFE11D48),
          isLight: true,
        );
      case AppSkin.cyber:
        return const SkinPalette(
          bgPrimary: Color(0xFF0B0714),
          bgSecondary: Color(0xFF140D26),
          surfaceGlass: Color(0xBD1A1230),
          surfaceSolid: Color(0xFF1A1230),
          borderSubtle: Color(0x21C4B5FD),
          borderStrong: Color(0x73A855F7),
          textPrimary: Color(0xFFF5F3FF),
          textMuted: Color(0xFF9CA3AF),
          accentPrimary: Color(0xFFA855F7),
          accentSecondary: Color(0xFFEC4899),
          accentGlow: Color(0x61A855F7),
          success: Color(0xFF34D399),
          warning: Color(0xFFFBBF24),
          danger: Color(0xFFFB7185),
        );
    }
  }
}

/// 通用毛玻璃高光边卡片组件
class GlassCard extends StatelessWidget {
  final SkinPalette palette;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool highlighted;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.palette,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.borderRadius = 24,
    this.highlighted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final box = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: padding,
          decoration: BoxDecoration(
            color: palette.surfaceGlass,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: highlighted ? palette.accentPrimary : palette.borderSubtle,
              width: highlighted ? 1.5 : 1.0,
            ),
            boxShadow: highlighted
                ? [
                    BoxShadow(
                      color: palette.accentGlow,
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    )
                  ]
                : null,
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return box;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: box),
    );
  }
}

/// 地区圆角渐变徽章 (HK / TW / JP / SG / US / KR / UK / DE)
class RegionBadge extends StatelessWidget {
  final String regionCode;
  final double size;

  const RegionBadge({super.key, required this.regionCode, this.size = 38});

  @override
  Widget build(BuildContext context) {
    final colors = switch (regionCode.toUpperCase()) {
      'HK' => const [Color(0xFFEF4444), Color(0xFFF97316)],
      'TW' => const [Color(0xFF3B82F6), Color(0xFFEF4444)],
      'JP' => const [Color(0xFFF43F5E), Color(0xFFFB7185)],
      'SG' => const [Color(0xFF10B981), Color(0xFF06B6D4)],
      'US' => const [Color(0xFF2563EB), Color(0xFF7C3AED)],
      'KR' => const [Color(0xFF0EA5E9), Color(0xFF6366F1)],
      'UK' => const [Color(0xFF4F46E5), Color(0xFFEC4899)],
      'DE' => const [Color(0xFFEAB308), Color(0xFFEF4444)],
      _ => const [Color(0xFF06B6D4), Color(0xFF3B82F6)],
    };

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Text(
        regionCode.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 12,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// 协议专属彩色胶囊标签
class ProtocolPill extends StatelessWidget {
  final String badge;

  const ProtocolPill({super.key, required this.badge});

  @override
  Widget build(BuildContext context) {
    Color tint = const Color(0xFF38BDF8);
    if (badge.contains('Hysteria')) {
      tint = const Color(0xFFF59E0B);
    } else if (badge.contains('TUIC')) {
      tint = const Color(0xFF10B981);
    } else if (badge.contains('WireGuard')) {
      tint = const Color(0xFFF43F5E);
    } else if (badge.contains('SS-2022')) {
      tint = const Color(0xFFA855F7);
    } else if (badge.contains('Trojan')) {
      tint = const Color(0xFF2DD4BF);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Text(
        badge,
        style: TextStyle(
          color: tint,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}

/// 4格动态信号强度 + 延迟色标徽章
class SignalLatencyBadge extends StatelessWidget {
  final int latencyMs;
  final SkinPalette palette;
  final bool measuring;
  final bool tcpOnly;
  final String timeoutLabel;

  const SignalLatencyBadge({
    super.key,
    required this.latencyMs,
    required this.palette,
    this.measuring = false,
    this.tcpOnly = false,
    this.timeoutLabel = 'Timeout',
  });

  @override
  Widget build(BuildContext context) {
    if (measuring) {
      return Text(
        '测速中',
        style: TextStyle(
          color: palette.accentPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
        ),
      );
    }

    if (latencyMs == -1) {
      return Text(
        '待测速',
        style: TextStyle(
          color: palette.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          fontFamily: 'monospace',
        ),
      );
    }

    if (latencyMs <= -2) {
      return Text(
        timeoutLabel,
        style: TextStyle(
          color: palette.danger,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
        ),
      );
    }

    final Color statusColor = tcpOnly
        ? palette.warning
        : (latencyMs < 80
            ? palette.success
            : (latencyMs < 180 ? palette.warning : palette.danger));
    final int activeBars = tcpOnly
        ? 2
        : (latencyMs < 80
            ? 4
            : (latencyMs < 150 ? 3 : (latencyMs < 250 ? 2 : 1)));

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          tcpOnly ? 'TCP ${latencyMs}ms' : '$latencyMs ms',
          style: TextStyle(
            color: statusColor,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
          ),
        ),
        const SizedBox(width: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(4, (idx) {
            final barIndex = idx + 1;
            final active = barIndex <= activeBars;
            return Container(
              width: 3,
              height: 4.0 + barIndex * 3.0,
              margin: const EdgeInsets.only(left: 1.5),
              decoration: BoxDecoration(
                color: active ? statusColor : palette.borderSubtle,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        ),
      ],
    );
  }
}
