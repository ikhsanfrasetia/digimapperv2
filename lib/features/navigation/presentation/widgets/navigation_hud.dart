import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/navigation/domain/providers/navigation_providers.dart';
import 'package:geotrack/features/navigation/presentation/widgets/navigation_arrow.dart';
import 'package:geotrack/features/navigation/presentation/screens/compass_navigation_screen.dart';

class NavigationHud extends ConsumerWidget {
  const NavigationHud({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(navigationSessionProvider);
    final target = session.target;

    if (!session.isActive || target == null) {
      return const SizedBox.shrink();
    }

    final isArrived = session.isArrived;

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.fromLTRB(14, 68, 14, 0),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isArrived ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
              width: 1.0,
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x180F172A), blurRadius: 16, offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. ARRIVED BANNER
              if (isArrived)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: const BoxDecoration(
                    color: Color(0xFF10B981),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle, color: Colors.white, size: 16),
                      SizedBox(width: 6),
                      Text(
                        'ARRIVED AT TARGET LOCATION',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),

              // 2. MAIN NAV METRIC CONTENT
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    // Navigation Rotating Guidance Arrow
                    GestureDetector(
                      onTap: () => CompassNavigationScreen.show(context),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: isArrived
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFE0F2FE),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isArrived ? const Color(0xFF10B981) : const Color(0xFF0284C7),
                          ),
                        ),
                        child: NavigationArrow(
                          relativeAngleDegrees: session.relativeArrowAngleDegrees,
                          size: 32,
                          isArrived: isArrived,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Target Name & Metrics
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  target.sourceType.label.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0284C7),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  target.title,
                                  style: const TextStyle(
                                    color: Color(0xFF0F172A),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(
                                session.formattedDistance,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: isArrived ? const Color(0xFF10B981) : const Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${session.formattedBearing} (${session.directionCardinal})',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                              ),
                              if (session.eta != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFDBEAFE)),
                                  ),
                                  child: Text(
                                    'ETA ${session.formattedEta}',
                                    style: const TextStyle(fontSize: 10, color: Color(0xFF2563EB), fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Actions
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.explore, color: Color(0xFF0284C7), size: 22),
                          tooltip: 'Open Compass Navigation',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => CompassNavigationScreen.show(context),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Color(0xFF64748B), size: 22),
                          tooltip: isArrived ? 'Done' : 'Cancel Navigation',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => ref.read(navigationSessionProvider.notifier).cancelNavigation(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
