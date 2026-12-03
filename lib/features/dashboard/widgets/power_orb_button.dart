import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../app/theme/skin_tokens.dart';

/// 旗舰级流光能量球一键连接开关 (带呼吸波纹 + 旋转星轨虚线环)
class PowerOrbButton extends StatefulWidget {
  final bool connected;
  final bool connecting;
  final SkinPalette palette;
  final VoidCallback onTap;

  const PowerOrbButton({
    super.key,
    required this.connected,
    required this.connecting,
    required this.palette,
    required this.onTap,
  });

  @override
  State<PowerOrbButton> createState() => _PowerOrbButtonState();
}

class _PowerOrbButtonState extends State<PowerOrbButton> with TickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  late final AnimationController _orbitCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
    _orbitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _orbitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return SizedBox(
      width: 176,
      height: 176,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.connected) ...[
            AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (context, _) {
                final t = _pulseCtrl.value;
                return Transform.scale(
                  scale: 0.88 + t * 0.36,
                  child: Container(
                    width: 136,
                    height: 136,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.accentGlow.withValues(alpha: (1.0 - t) * 0.45),
                    ),
                  ),
                );
              },
            ),
            AnimatedBuilder(
              animation: _orbitCtrl,
              builder: (context, _) {
                return Transform.rotate(
                  angle: _orbitCtrl.value * 2 * math.pi,
                  child: CustomPaint(
                    size: const Size(162, 162),
                    painter: _DashedOrbitPainter(color: p.borderStrong),
                  ),
                );
              },
            ),
          ],
          GestureDetector(
            onTap: widget.onTap,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: widget.connected
                      ? p.brandGradient
                      : LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [p.surfaceSolid, p.bgPrimary],
                        ),
                  border: Border.all(
                    color: widget.connected ? Colors.white.withValues(alpha: 0.35) : p.borderSubtle,
                    width: 2,
                  ),
                  boxShadow: [
                    if (widget.connected)
                      BoxShadow(
                        color: p.accentGlow,
                        blurRadius: 36,
                        spreadRadius: 4,
                        offset: const Offset(0, 10),
                      ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.power_settings_new_rounded,
                      size: 38,
                      color: widget.connected ? Colors.white : p.textMuted,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.connecting
                          ? '连接握手中'
                          : (widget.connected ? '已安全加速' : '点击开启'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: widget.connected ? Colors.white : p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedOrbitPainter extends CustomPainter {
  final Color color;
  const _DashedOrbitPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final radius = size.width / 2;
    final center = Offset(radius, radius);
    const dashCount = 28;
    const step = (2 * math.pi) / dashCount;
    for (int i = 0; i < dashCount; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        i * step,
        step * 0.55,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedOrbitPainter oldDelegate) => oldDelegate.color != color;
}
