import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/navigation/domain/providers/navigation_providers.dart';
import 'package:geotrack/features/navigation/presentation/widgets/navigation_arrow.dart';
import 'package:geotrack/features/map/domain/providers/map_orientation_provider.dart';

class CompassNavigationScreen extends ConsumerWidget {
  const CompassNavigationScreen({super.key});

  static void show(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => const CompassNavigationScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(navigationSessionProvider);
    final compassHeading = ref.watch(deviceCompassHeadingProvider).value ?? 0.0;
    final target = session.target;

    if (!session.isActive || target == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('COMPASS NAVIGATION'),
          backgroundColor: Colors.black87,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Text('No active navigation session', style: TextStyle(color: Colors.grey)),
        ),
      );
    }

    final isArrived = session.isArrived;
    final relativeAngle = session.relativeArrowAngleDegrees;

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        title: Text(
          target.title.toUpperCase(),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.close, color: Colors.orangeAccent),
            tooltip: 'Stop Navigation',
            onPressed: () {
              ref.read(navigationSessionProvider.notifier).cancelNavigation();
              Navigator.pop(context);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // 1. TOP TARGET METRIC STRIP
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isArrived
                    ? Colors.green.withValues(alpha: 0.15)
                    : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isArrived ? Colors.greenAccent : Colors.white12,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        target.sourceType.label.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: isArrived ? Colors.greenAccent : Colors.tealAccent,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        target.title,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: isArrived ? Colors.green : Colors.teal.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      session.status.label,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),

            // 2. LARGE COMPASS RADAR DIAL
            Expanded(
              child: Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = min(constraints.maxWidth, constraints.maxHeight) * 0.85;

                    return SizedBox(
                      width: size,
                      height: size,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Rotating Compass Rose (tracks device heading)
                          Transform.rotate(
                            angle: -compassHeading * (pi / 180.0),
                            child: CustomPaint(
                              size: Size(size, size),
                              painter: _CompassDialPainter(),
                            ),
                          ),

                          // Target Bearing Line & Pointer
                          Transform.rotate(
                            angle: (session.targetBearingDegrees - compassHeading) * (pi / 180.0),
                            child: CustomPaint(
                              size: Size(size, size),
                              painter: _TargetBearingLinePainter(isArrived: isArrived),
                            ),
                          ),

                          // Center Guidance Arrow & Distance Display
                          Container(
                            width: size * 0.46,
                            height: size * 0.46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF1E293B),
                              border: Border.all(
                                color: isArrived ? Colors.greenAccent : Colors.tealAccent.withValues(alpha: 0.8),
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (isArrived ? Colors.greenAccent : Colors.tealAccent).withValues(alpha: 0.2),
                                  blurRadius: 16,
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                NavigationArrow(
                                  relativeAngleDegrees: relativeAngle,
                                  size: 40,
                                  isArrived: isArrived,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  session.formattedDistance,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: isArrived ? Colors.greenAccent : Colors.white,
                                  ),
                                ),
                                Text(
                                  'BEARING ${session.formattedBearing}',
                                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),

            // 3. BOTTOM METRICS (ETA, SPEED, DIRECTION)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _NavMetric(
                    label: 'DIRECTION',
                    value: session.directionCardinal,
                    sub: session.formattedBearing,
                  ),
                  _NavMetric(
                    label: 'EST. TIME',
                    value: session.formattedEta,
                    sub: 'to target',
                  ),
                  _NavMetric(
                    label: 'SPEED',
                    value: session.formattedSpeed,
                    sub: 'current',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavMetric extends StatelessWidget {
  final String label;
  final String value;
  final String sub;

  const _NavMetric({required this.label, required this.value, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.tealAccent)),
        const SizedBox(height: 1),
        Text(sub, style: const TextStyle(fontSize: 10, color: Colors.grey)),
      ],
    );
  }
}

class _CompassDialPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = (size.width / 2) - 8;

    final ringPaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, r, ringPaint);

    final tickPaint = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1.0;

    for (int deg = 0; deg < 360; deg += 30) {
      final rad = deg * (pi / 180.0);
      final isCardinal = deg % 90 == 0;
      final tickLen = isCardinal ? 14.0 : 8.0;

      final p1 = Offset(center.dx + (r - tickLen) * sin(rad), center.dy - (r - tickLen) * cos(rad));
      final p2 = Offset(center.dx + r * sin(rad), center.dy - r * cos(rad));
      canvas.drawLine(p1, p2, tickPaint);
    }

    _drawText(canvas, 'N', Offset(center.dx, center.dy - r + 18), color: Colors.redAccent, isBold: true);
    _drawText(canvas, 'E', Offset(center.dx + r - 18, center.dy), color: Colors.white70);
    _drawText(canvas, 'S', Offset(center.dx, center.dy + r - 18), color: Colors.white70);
    _drawText(canvas, 'W', Offset(center.dx - r + 18, center.dy), color: Colors.white70);
  }

  void _drawText(Canvas canvas, String text, Offset pos, {Color color = Colors.white, bool isBold = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: 13, fontWeight: isBold ? FontWeight.bold : FontWeight.normal),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    tp.paint(canvas, Offset(pos.dx - (tp.width / 2), pos.dy - (tp.height / 2)));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TargetBearingLinePainter extends CustomPainter {
  final bool isArrived;

  _TargetBearingLinePainter({required this.isArrived});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = (size.width / 2) - 8;

    final linePaint = Paint()
      ..color = isArrived ? Colors.greenAccent : Colors.tealAccent
      ..strokeWidth = 2.5;

    // Line from center to edge of compass pointing at target
    final targetPos = Offset(center.dx, center.dy - r);
    canvas.drawLine(center, targetPos, linePaint);

    final targetMarkerPaint = Paint()
      ..color = isArrived ? Colors.greenAccent : Colors.tealAccent
      ..style = PaintingStyle.fill;
    canvas.drawCircle(targetPos, 6, targetMarkerPaint);
  }

  @override
  bool shouldRepaint(covariant _TargetBearingLinePainter oldDelegate) => oldDelegate.isArrived != isArrived;
}
