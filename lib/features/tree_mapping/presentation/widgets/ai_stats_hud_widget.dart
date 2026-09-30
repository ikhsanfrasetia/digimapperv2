import 'package:flutter/material.dart';
import '../../domain/models/ai_performance_metric.dart';
import '../../domain/models/position_fix.dart';
import '../../../gnss/domain/models/gnss_status_data.dart';

/// Compact AI status bar for normal camera view.
/// Shows: ● AI RUNNING | PREV 30 FPS | STREAM 8 FPS | AI 2.6 FPS | 370 ms | 48 ms | 1 OBJ | [DEBUG]
/// Tapping opens a bottom sheet with full stage breakdown, rejection audit, and GNSS satellite inspection.
class AiStatsHudWidget extends StatelessWidget {
  final AiPerformanceMetric metric;
  final int activeTrackCount;
  final int rawObjCount;
  final bool showRawDebug;
  final bool isEcoMode;
  final PositionFix? positionFix;
  final GnssStatusData? gnssData;
  final VoidCallback? onRunStaticTest;

  const AiStatsHudWidget({
    super.key,
    required this.metric,
    required this.activeTrackCount,
    this.rawObjCount = 0,
    this.showRawDebug = false,
    this.isEcoMode = false,
    this.positionFix,
    this.gnssData,
    this.onRunStaticTest,
  });

  Color _statusColor() {
    final s = metric.engineStatus;
    if (s == 'RUNNING' || s == 'READY') return const Color(0xFF00E676);
    if (s.contains('ERROR')) return Colors.redAccent;
    if (s == 'INITIALIZING' || s.contains('LOADING')) return Colors.amberAccent;
    return Colors.white54;
  }

  String _statusIcon() {
    final s = metric.engineStatus;
    if (s == 'RUNNING') return '●';
    if (s == 'READY') return '●';
    if (s.contains('ERROR')) return '✕';
    return '○';
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor();
    final isError = metric.engineStatus.contains('ERROR');
    final double prevFps = metric.previewFps > 0 ? metric.previewFps : 30.0;
    
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => _showDebugSheet(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xDD101820),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: statusColor.withValues(alpha: 0.5), width: 1),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Status indicator
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_statusIcon()} AI ${metric.engineStatus}',
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                        if (!isError) ...[
                          const SizedBox(width: 6),
                          _chip('PREV ${prevFps.toStringAsFixed(0)} FPS'),
                          const SizedBox(width: 4),
                          _chip('STREAM ${metric.streamFps.toStringAsFixed(0)} FPS'),
                          const SizedBox(width: 4),
                          _chip('AI ${metric.aiFps.toStringAsFixed(1)} FPS'),
                          const SizedBox(width: 4),
                          _chip('${metric.inferenceTimeMs} ms'),
                          const SizedBox(width: 4),
                          _chip('${metric.frameAgeMs} ms AGE'),
                          const SizedBox(width: 4),
                          _chip('$activeTrackCount OBJ'),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: showRawDebug ? Colors.tealAccent.withValues(alpha: 0.2) : Colors.teal.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    showRawDebug ? 'DEBUG ON' : 'DEBUG',
                    style: const TextStyle(
                      color: Colors.tealAccent,
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Debug Strip when DEBUG is ON
        if (showRawDebug) ...[
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xEE0A1826),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.4)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Text(
                      'RAW:${metric.rawDetectionCount} | PALM:${metric.palmDetectionCount} | ACC:${metric.acceptedCount} | REJ_CONF:${metric.rejectedByConfidence} | REJ_GEO:${metric.rejectedByGeometry} | MAX:${(metric.maxScore * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 9.0, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                    ),
                  ),
                ),
                if (metric.rawClassesSummary.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(
                    metric.rawClassesSummary,
                    style: const TextStyle(color: Colors.amberAccent, fontSize: 8.5, fontFamily: 'monospace'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _chip(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white70,
        fontSize: 10,
        fontWeight: FontWeight.w500,
        fontFamily: 'monospace',
      ),
    );
  }

  void _showDebugSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0A1420),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.75,
        minChildSize: 0.40,
        maxChildSize: 0.95,
        expand: false,
        builder: (ctx, scrollController) => _AiDebugPanel(
          metric: metric,
          activeTrackCount: activeTrackCount,
          positionFix: positionFix,
          gnssData: gnssData,
          onRunStaticTest: onRunStaticTest,
          scrollController: scrollController,
        ),
      ),
    );
  }
}

class _AiDebugPanel extends StatelessWidget {
  final AiPerformanceMetric metric;
  final int activeTrackCount;
  final PositionFix? positionFix;
  final GnssStatusData? gnssData;
  final VoidCallback? onRunStaticTest;
  final ScrollController scrollController;

  const _AiDebugPanel({
    required this.metric,
    required this.activeTrackCount,
    this.positionFix,
    this.gnssData,
    this.onRunStaticTest,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    final isError = metric.engineStatus.contains('ERROR');
    final double prevFps = metric.previewFps > 0 ? metric.previewFps : 30.0;

    final int visibleSats = gnssData?.satellitesVisible ?? 0;
    final int usedSats = gnssData?.satellitesUsedInFix ?? 0;
    final bool callbackActive = gnssData?.isCallbackActive ?? false;
    final String provider = positionFix?.sourceLabel ?? 'GNSS';
    final double accuracy = positionFix?.accuracy ?? 0.0;
    final String usedInFixRaw = gnssData?.usedInFixRawString ?? 'NONE';

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.all(16),
      children: [
        // Drag handle
        Center(
          child: Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        
        // Header
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: isError ? Colors.redAccent : const Color(0xFF00E676),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'AI, CAMERA & GNSS PERFORMANCE AUDIT',
              style: TextStyle(
                color: Colors.tealAccent,
                fontSize: 13,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            Text(
              'AUDIT V2',
              style: TextStyle(
                color: Colors.amberAccent.withValues(alpha: 0.8),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const Divider(color: Colors.white24, height: 24),
        
        // 1. SEPARATE PIPELINE STAGES & LATENCY
        _section('1. SEPARATE CAMERA & AI FPS PIPELINE'),
        Row(
          children: [
            Expanded(child: _metricBox('PREVIEW FPS', prevFps.toStringAsFixed(1), color: Colors.greenAccent)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('STREAM FPS', metric.streamFps.toStringAsFixed(1), color: Colors.cyanAccent)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('AI FPS', metric.aiFps.toStringAsFixed(1), color: Colors.tealAccent)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _metricBox('INFERENCE', '${metric.inferenceTimeMs} ms', color: Colors.amberAccent)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('FRAME AGE', '${metric.frameAgeMs} ms', color: metric.frameAgeMs > 400 ? Colors.orangeAccent : Colors.greenAccent)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('TOTAL CYCLE', '${metric.totalCycleMs} ms', color: Colors.white)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _metricBox('PREPROC', '${metric.preprocessTimeMs} ms', color: Colors.white70)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('DROPPED', '${metric.droppedFrames}', color: Colors.white70)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('SKIPPED STALE', '${metric.skippedStaleFrames}', color: Colors.white70)),
          ],
        ),

        const SizedBox(height: 16),
        
        // 2. AI SENSITIVITY & REJECTION AUDIT
        _section('2. AI SENSITIVITY & REJECTION AUDIT'),
        _row('ACQUIRE THRESHOLD', '${(metric.acquireThreshold * 100).toStringAsFixed(0)}% (A/B Test range: 50% - 60%)', Colors.tealAccent),
        _row('RETAIN THRESHOLD', '${(metric.retainThreshold * 100).toStringAsFixed(0)}% (A/B Test range: 30% - 40%)', Colors.cyanAccent),
        _row('RAW CANDIDATES', '${metric.rawDetectionCount}', Colors.white),
        _row('PALM CANDIDATES', '${metric.palmDetectionCount}', Colors.greenAccent),
        _row('MAX RAW SCORE', '${(metric.maxScore * 100).toStringAsFixed(1)}% (${metric.highestClass})', Colors.amberAccent),
        _row('ACCEPTED OBJECTS', '${metric.acceptedCount}', const Color(0xFF00E676)),
        _row('REJ. CONFIDENCE', '${metric.rejectedByConfidence}', metric.rejectedByConfidence > 0 ? Colors.amberAccent : Colors.white54),
        _row('REJ. GEOMETRY', '${metric.rejectedByGeometry}', metric.rejectedByGeometry > 0 ? Colors.orangeAccent : Colors.white54),
        _row('REJ. NON-PALM CLASS', '${metric.rejectedByClass}', metric.rejectedByClass > 0 ? Colors.redAccent : Colors.white54),

        const SizedBox(height: 16),

        // 3. GNSS VISIBLE VS USED SATELLITE AUDIT
        _section('3. GNSS VISIBLE VS USED SATELLITES'),
        Row(
          children: [
            Expanded(child: _metricBox('VISIBLE', '$visibleSats', color: Colors.cyanAccent)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('USED IN FIX', '$usedSats', color: usedSats >= 4 ? Colors.greenAccent : Colors.amberAccent)),
            const SizedBox(width: 8),
            Expanded(child: _metricBox('ACCURACY', '${accuracy.toStringAsFixed(1)}m', color: accuracy <= 5.0 ? Colors.greenAccent : Colors.redAccent)),
          ],
        ),
        const SizedBox(height: 8),
        _row('LOCATION PROVIDER', provider, Colors.white),
        _row('GNSS CALLBACK', callbackActive ? 'ACTIVE (GnssStatus.Callback)' : 'INACTIVE / WAITING', callbackActive ? Colors.greenAccent : Colors.amberAccent),
        _row('USED-IN-FIX RAW', usedInFixRaw, Colors.tealAccent),
        _row('COUNTING GATE', accuracy <= 5.0 ? 'READY (Accuracy ≤ 5.0m)' : 'PAUSED (Accuracy > 5.0m)', accuracy <= 5.0 ? Colors.greenAccent : Colors.amberAccent),

        // 4. GNSS SATELLITE TABLE DEBUG
        if (gnssData != null && gnssData!.satellites.isNotEmpty) ...[
          const SizedBox(height: 16),
          _section('4. GNSS SATELLITE TABLE (REALTIME)'),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0x880E1824),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              children: [
                const Row(
                  children: [
                    Expanded(flex: 2, child: Text('PRN', style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold))),
                    Expanded(flex: 2, child: Text('CONST', style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold))),
                    Expanded(flex: 2, child: Text('C/N0', style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold))),
                    Expanded(flex: 2, child: Text('ELEV/AZI', style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold))),
                    Expanded(flex: 2, child: Text('USED', style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold))),
                  ],
                ),
                const Divider(color: Colors.white12, height: 12),
                ...gnssData!.satellites.take(12).map((s) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(flex: 2, child: Text(s.displayCode, style: const TextStyle(color: Colors.white, fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.bold))),
                        Expanded(flex: 2, child: Text(s.constellation.name.toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 9.5))),
                        Expanded(flex: 2, child: Text('${s.cn0DbHz.toStringAsFixed(0)} dB', style: TextStyle(color: s.cn0DbHz >= 28 ? Colors.tealAccent : Colors.white54, fontSize: 10, fontFamily: 'monospace'))),
                        Expanded(flex: 2, child: Text('${s.elevation.toStringAsFixed(0)}°/${s.azimuth.toStringAsFixed(0)}°', style: const TextStyle(color: Colors.white54, fontSize: 9.5, fontFamily: 'monospace'))),
                        Expanded(
                          flex: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: s.usedInFix ? Colors.green.withValues(alpha: 0.2) : Colors.transparent,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              s.usedInFix ? 'USED' : 'NOT USED',
                              style: TextStyle(
                                color: s.usedInFix ? Colors.greenAccent : Colors.white30,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                if (gnssData!.satellites.length > 12)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '+ ${gnssData!.satellites.length - 12} more visible satellites',
                      style: const TextStyle(color: Colors.white38, fontSize: 9.5, fontStyle: FontStyle.italic),
                    ),
                  ),
              ],
            ),
          ),
        ],
        
        const SizedBox(height: 16),
        
        // Static test button
        if (onRunStaticTest != null) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.science, size: 16),
              label: const Text('RUN STATIC AI TEST (test_image.jpg)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                onRunStaticTest!();
                Navigator.of(context).pop();
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.white54,
          fontSize: 11,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _row(String label, String value, Color valueColor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              '$label:',
              style: const TextStyle(color: Colors.white38, fontSize: 10.5, fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(color: valueColor, fontSize: 10.5, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricBox(String label, String value, {Color color = Colors.white}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white38, fontSize: 9, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}
