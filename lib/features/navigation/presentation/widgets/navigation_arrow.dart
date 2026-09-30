import 'dart:math';
import 'package:flutter/material.dart';

class NavigationArrow extends StatelessWidget {
  final double relativeAngleDegrees;
  final double size;
  final bool isArrived;

  const NavigationArrow({
    super.key,
    required this.relativeAngleDegrees,
    this.size = 36.0,
    this.isArrived = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isArrived ? Colors.greenAccent : Colors.tealAccent;
    final rad = relativeAngleDegrees * (pi / 180.0);

    return SizedBox(
      width: size,
      height: size,
      child: isArrived
          ? Center(
              child: Icon(
                Icons.check_circle,
                color: Colors.greenAccent,
                size: size * 0.85,
              ),
            )
          : Transform.rotate(
              angle: rad,
              child: CustomPaint(
                painter: _ArrowPainter(color: color),
              ),
            ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  final Color color;

  _ArrowPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);

    final path = Path();
    final w = size.width;
    final h = size.height;

    // Sharp Pointer Navigation Arrow pointing upwards
    path.moveTo(w / 2, 2); // Top tip
    path.lineTo(w - 4, h - 4); // Bottom right
    path.lineTo(w / 2, h - (h * 0.28)); // Inner bottom notch
    path.lineTo(4, h - 4); // Bottom left
    path.close();

    canvas.drawPath(path, glowPaint);
    canvas.drawPath(path, paint);

    // Border line
    final strokePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _ArrowPainter oldDelegate) => oldDelegate.color != color;
}
