import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../app/theme/skin_tokens.dart';

/// 平滑三次贝塞尔双轨实时网速面积图 (下行渐变主曲线 + 上行辅曲线 + 实时发光游标)
class BezierTrafficChart extends StatelessWidget {
  final List<double> downHistory;
  final List<double> upHistory;
  final bool connected;
  final SkinPalette palette;

  const BezierTrafficChart({
    super.key,
    required this.downHistory,
    required this.upHistory,
    required this.connected,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 118,
      width: double.infinity,
      child: CustomPaint(
        painter: _BezierChartPainter(
          downHistory: downHistory,
          upHistory: upHistory,
          connected: connected,
          palette: palette,
        ),
      ),
    );
  }
}

class _BezierChartPainter extends CustomPainter {
  final List<double> downHistory;
  final List<double> upHistory;
  final bool connected;
  final SkinPalette palette;

  const _BezierChartPainter({
    required this.downHistory,
    required this.upHistory,
    required this.connected,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = palette.borderSubtle
      ..strokeWidth = 1;

    for (final ratio in [0.16, 0.54, 0.92]) {
      final y = size.height * ratio;
      double x = 0;
      while (x < size.width) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), gridPaint);
        x += 8;
      }
    }

    if (downHistory.length < 2) return;
    double maxVal = 3000;
    for (final v in downHistory) {
      if (v > maxVal) maxVal = v;
    }

    final downCoords = _computePoints(downHistory, size, maxVal);
    final upCoords = _computePoints(upHistory, size, maxVal);

    _drawSmoothSeries(
      canvas: canvas,
      size: size,
      points: upCoords,
      strokeColor: palette.success,
      strokeWidth: 2.0,
      fillAlphaTop: 0.18,
      drawEndDot: false,
    );

    _drawSmoothSeries(
      canvas: canvas,
      size: size,
      points: downCoords,
      strokeColor: palette.accentPrimary,
      strokeWidth: 2.8,
      fillAlphaTop: 0.35,
      drawEndDot: connected,
    );
  }

  List<Offset> _computePoints(List<double> series, Size size, double maxVal) {
    final padBottom = size.height * 0.08;
    final usableHeight = size.height - padBottom - 14;
    return List.generate(series.length, (i) {
      final val = connected ? series[i] : 0.0;
      final x = (i / (series.length - 1)) * size.width;
      final y = size.height - padBottom - (val / maxVal) * usableHeight;
      return Offset(x, y);
    });
  }

  void _drawSmoothSeries({
    required Canvas canvas,
    required Size size,
    required List<Offset> points,
    required Color strokeColor,
    required double strokeWidth,
    required double fillAlphaTop,
    required bool drawEndDot,
  }) {
    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final cx = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(cx, p0.dy, cx, p1.dy, p1.dx, p1.dy);
    }

    final baseLineY = size.height * 0.92;
    final fillPath = Path.from(linePath)
      ..lineTo(size.width, baseLineY)
      ..lineTo(0, baseLineY)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          strokeColor.withValues(alpha: fillAlphaTop),
          strokeColor.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, strokePaint);

    if (drawEndDot) {
      final last = points.last;
      canvas.drawCircle(last, 5.0, Paint()..color = strokeColor);
      canvas.drawCircle(
        last,
        5.0,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BezierChartPainter oldDelegate) {
    return oldDelegate.downHistory != downHistory ||
        oldDelegate.connected != connected ||
        oldDelegate.palette != palette;
  }
}
