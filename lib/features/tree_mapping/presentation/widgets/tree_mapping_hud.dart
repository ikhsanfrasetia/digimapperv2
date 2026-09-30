import 'package:flutter/material.dart';
import '../../domain/models/active_tree_target.dart';
import '../../domain/models/position_fix.dart';

/// Clean, compact HUD for Phase 1C.4 with prominent "POKOK TERHITUNG" counter,
/// left/right active target states, temporary +1 POKOK animation badge, and GPS/AI telemetry.
class TreeMappingHud extends StatelessWidget {
  final int totalCounted;
  final int leftCount;
  final int rightCount;
  final ActiveTreeTarget? leftTarget;
  final ActiveTreeTarget? rightTarget;
  final PositionFix? positionFix;
  final String? recentCountNotification;
  final VoidCallback? onOpenDebug;

  const TreeMappingHud({
    super.key,
    required this.totalCounted,
    this.leftCount = 0,
    this.rightCount = 0,
    this.leftTarget,
    this.rightTarget,
    this.positionFix,
    this.recentCountNotification,
    this.onOpenDebug,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Temporary +1 POKOK Banner Notification
        if (recentCountNotification != null)
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xEE00E676),
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x6600E676),
                    blurRadius: 12,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_circle, color: Colors.black87, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    recentCountNotification!,
                    style: const TextStyle(
                      color: Colors.black87,
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
          ),

        // 2. Main POKOK TERHITUNG Counter Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xEE101820),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.4), width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Left side: Label + Total Count
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'POKOK TERHITUNG',
                    style: TextStyle(
                      color: Color(0xFF00E5FF),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$totalCounted',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      fontFamily: 'monospace',
                      height: 1.0,
                    ),
                  ),
                ],
              ),

              // Right side: Left / Right Breakdown Badges
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _sideCountBadge('LEFT', leftCount, Colors.cyanAccent),
                  const SizedBox(width: 8),
                  _sideCountBadge('RIGHT', rightCount, Colors.amberAccent),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 8),

        // 3. Active Target Status Summary Row
        Row(
          children: [
            Expanded(
              child: _targetStatusChip(
                sideLabel: 'LEFT',
                target: leftTarget,
                accentColor: Colors.cyanAccent,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _targetStatusChip(
                sideLabel: 'RIGHT',
                target: rightTarget,
                accentColor: Colors.amberAccent,
              ),
            ),
          ],
        ),

        const SizedBox(height: 8),

        // 4. GNSS Status & Accuracy Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xDD0D131A),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.gps_fixed,
                      size: 13,
                      color: positionFix != null && positionFix!.accuracy <= 5.0
                          ? const Color(0xFF00E676)
                          : (positionFix != null ? Colors.amberAccent : Colors.white38),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        positionFix != null
                            ? 'GPS ${positionFix!.accuracy.toStringAsFixed(1)}m • ${positionFix!.accuracy <= 5.0 ? "COUNTING READY (≤5m)" : "COUNTING PAUSED (GPS > 5m)"}'
                            : 'GPS — • WAITING FOR FIX',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: positionFix != null && positionFix!.accuracy <= 5.0
                              ? const Color(0xFF00E676)
                              : (positionFix != null ? Colors.amberAccent : Colors.white70),
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (onOpenDebug != null)
                GestureDetector(
                  onTap: onOpenDebug,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.teal.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.4)),
                    ),
                    child: const Text(
                      'DEBUG',
                      style: TextStyle(color: Colors.tealAccent, fontSize: 8, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sideCountBadge(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 1),
          Text(
            '$count',
            style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w900, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }

  Widget _targetStatusChip({
    required String sideLabel,
    required ActiveTreeTarget? target,
    required Color accentColor,
  }) {
    final bool hasTarget = target != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: hasTarget ? const Color(0xEE141E28) : const Color(0x66101820),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasTarget ? accentColor.withValues(alpha: 0.5) : Colors.white12,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: hasTarget ? accentColor : Colors.white24,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              hasTarget
                  ? '$sideLabel: ${target.treeId} • ${target.stateLabel} (${target.estimatedDistance.toStringAsFixed(1)}m)'
                  : '$sideLabel: SEARCHING...',
              style: TextStyle(
                color: hasTarget ? Colors.white : Colors.white38,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
