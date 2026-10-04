import 'dart:math';
import 'package:flutter/material.dart';
import '../../domain/models/gnss_status_data.dart';
import '../../domain/models/satellite_info.dart';
import '../../domain/models/gnss_constellation.dart';

class SkyViewWidget extends StatefulWidget {
  final GnssStatusData data;
  final GnssConstellation? selectedConstellation;

  const SkyViewWidget({
    super.key,
    required this.data,
    this.selectedConstellation,
  });

  @override
  State<SkyViewWidget> createState() => _SkyViewWidgetState();
}

class _SkyViewWidgetState extends State<SkyViewWidget> {
  SatelliteInfo? _selectedSatellite;

  void _showSatelliteDetail(BuildContext context, SatelliteInfo sat) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 16,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: sat.constellation.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: sat.constellation.color),
                    ),
                    child: Text(
                      sat.displayCode,
                      style: TextStyle(
                        color: sat.constellation.color,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${sat.constellation.displayName} #${sat.svid}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        sat.usedInFix ? 'USED IN POSITION FIX' : 'VISIBLE / NOT USED',
                        style: TextStyle(
                          fontSize: 12,
                          color: sat.usedInFix ? const Color(0xFF10B981) : const Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const Divider(height: 24, color: Color(0xFFF1F5F9)),
              Row(
                children: [
                  Expanded(child: _InfoTile(label: 'Elevation', value: '${sat.elevation.toStringAsFixed(1)}°')),
                  Expanded(child: _InfoTile(label: 'Azimuth', value: '${sat.azimuth.toStringAsFixed(1)}°')),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _InfoTile(
                      label: 'Signal (C/N0)',
                      value: '${sat.cn0DbHz.toStringAsFixed(1)} dB-Hz',
                    ),
                  ),
                  Expanded(child: _InfoTile(label: 'Signal Quality', value: sat.signalQuality.label)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _InfoTile(label: 'Carrier Frequency', value: sat.frequencyLabel)),
                  Expanded(
                    child: _InfoTile(
                      label: 'Ephemeris / Almanac',
                      value: '${sat.hasEphemeris ? "Eph ✓" : "No Eph"} | ${sat.hasAlmanac ? "Alm ✓" : "No Alm"}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredSats = widget.selectedConstellation != null
        ? widget.data.satellites.where((s) => s.constellation == widget.selectedConstellation).toList()
        : widget.data.satellites;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = min(constraints.maxWidth, constraints.maxHeight) * 0.92;
        return Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x06000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: SizedBox(
              width: size,
              height: size,
              child: GestureDetector(
                onTapUp: (details) {
                  // Hit test for satellite tap
                  final center = Offset(size / 2, size / 2);
                  final maxR = (size / 2) - 24;

                  for (final sat in filteredSats) {
                    final elevNorm = (90.0 - sat.elevation.clamp(0.0, 90.0)) / 90.0;
                    final r = elevNorm * maxR;
                    final azRad = sat.azimuth * (pi / 180.0);
                    final satPos = Offset(
                      center.dx + r * sin(azRad),
                      center.dy - r * cos(azRad),
                    );

                    if ((details.localPosition - satPos).distance <= 18) {
                      setState(() => _selectedSatellite = sat);
                      _showSatelliteDetail(context, sat);
                      return;
                    }
                  }
                },
                child: CustomPaint(
                  painter: _SkyViewPainter(
                    satellites: filteredSats,
                    selectedSatellite: _selectedSatellite,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SkyViewPainter extends CustomPainter {
  final List<SatelliteInfo> satellites;
  final SatelliteInfo? selectedSatellite;

  _SkyViewPainter({
    required this.satellites,
    this.selectedSatellite,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = (size.width / 2) - 24;

    // 1. Draw Background Clean Canvas Disc
    final bgPaint = Paint()
      ..color = const Color(0xFFF8FAFC)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, maxR, bgPaint);

    // 2. Draw Elevation Concentric Rings (0°, 30°, 60°)
    final ringPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final ring30 = maxR * (60.0 / 90.0); // 30° elev
    final ring60 = maxR * (30.0 / 90.0); // 60° elev

    final outerRingPaint = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawCircle(center, maxR, outerRingPaint);
    canvas.drawCircle(center, ring30, ringPaint);
    canvas.drawCircle(center, ring60, ringPaint);

    // Center Zenith Cross (+)
    final crossPaint = Paint()
      ..color = const Color(0xFF94A3B8)
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(center.dx - 8, center.dy), Offset(center.dx + 8, center.dy), crossPaint);
    canvas.drawLine(Offset(center.dx, center.dy - 8), Offset(center.dx, center.dy + 8), crossPaint);

    // Crosshair axes (N-S, W-E)
    canvas.drawLine(Offset(center.dx, center.dy - maxR), Offset(center.dx, center.dy + maxR), ringPaint);
    canvas.drawLine(Offset(center.dx - maxR, center.dy), Offset(center.dx + maxR, center.dy), ringPaint);

    // 3. Draw Cardinal Labels (N, E, S, W)
    _drawText(canvas, 'N', Offset(center.dx, center.dy - maxR - 14), color: const Color(0xFFEF4444), isBold: true);
    _drawText(canvas, 'E', Offset(center.dx + maxR + 12, center.dy), color: const Color(0xFF475569), isBold: true);
    _drawText(canvas, 'S', Offset(center.dx, center.dy + maxR + 12), color: const Color(0xFF475569), isBold: true);
    _drawText(canvas, 'W', Offset(center.dx - maxR - 12, center.dy), color: const Color(0xFF475569), isBold: true);

    // Draw Ring Elevation Labels
    _drawText(canvas, '30°', Offset(center.dx + ring30 + 2, center.dy - 8), color: const Color(0xFF94A3B8), fontSize: 9);
    _drawText(canvas, '60°', Offset(center.dx + ring60 + 2, center.dy - 8), color: const Color(0xFF94A3B8), fontSize: 9);

    // 4. Draw Satellite Markers
    for (final sat in satellites) {
      final elevNorm = (90.0 - sat.elevation.clamp(0.0, 90.0)) / 90.0;
      final r = elevNorm * maxR;
      final azRad = sat.azimuth * (pi / 180.0);

      final satPos = Offset(
        center.dx + r * sin(azRad),
        center.dy - r * cos(azRad),
      );

      final satColor = sat.constellation.color;
      final isUsed = sat.usedInFix;

      // Outer ring for selected satellite
      if (selectedSatellite?.svid == sat.svid && selectedSatellite?.constellation == sat.constellation) {
        final highlightPaint = Paint()
          ..color = const Color(0xFF10B981)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5;
        canvas.drawCircle(satPos, 14, highlightPaint);
      }

      // Satellite Circle Badge
      final badgePaint = Paint()
        ..color = isUsed ? satColor : satColor.withValues(alpha: 0.25)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(satPos, 11, badgePaint);

      final borderPaint = Paint()
        ..color = isUsed ? Colors.white : satColor.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isUsed ? 1.5 : 1.0;
      canvas.drawCircle(satPos, 11, borderPaint);

      // SVID Text
      _drawText(
        canvas,
        '${sat.constellation.prefixLetter}${sat.svid}',
        satPos,
        fontSize: 8.5,
        color: isUsed ? Colors.white : const Color(0xFF0F172A),
        isBold: true,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset pos, {
    Color color = const Color(0xFF0F172A),
    double fontSize = 11,
    bool isBold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    tp.paint(canvas, Offset(pos.dx - (tp.width / 2), pos.dy - (tp.height / 2)));
  }

  @override
  bool shouldRepaint(covariant _SkyViewPainter oldDelegate) {
    return oldDelegate.satellites != satellites || oldDelegate.selectedSatellite != selectedSatellite;
  }
}

class _InfoTile extends StatelessWidget {
  final String label;
  final String value;

  const _InfoTile({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      margin: const EdgeInsets.only(right: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }
}
