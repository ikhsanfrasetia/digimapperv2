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
            color: Colors.black.withValues(alpha: 0.90),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isArrived ? Colors.greenAccent : Colors.tealAccent.withValues(alpha: 0.7),
              width: 1.5,
            ),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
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
                    color: Color(0xFF1B5E20),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle, color: Colors.greenAccent, size: 16),
                      SizedBox(width: 6),
                      Text(
                        'ARRIVED AT TARGET LOCATION',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          letterSpacing: 0.8,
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
                              ? Colors.green.withValues(alpha: 0.2)
                              : Colors.teal.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isArrived ? Colors.greenAccent : Colors.tealAccent,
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
                                  color: Colors.white10,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  target.sourceType.label.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.tealAccent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  target.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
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
                                  fontWeight: FontWeight.bold,
                                  color: isArrived ? Colors.greenAccent : Colors.white,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${session.formattedBearing} (${session.directionCardinal})',
                                style: const TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                              if (session.eta != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.blueAccent.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'ETA ${session.formattedEta}',
                                    style: const TextStyle(fontSize: 10, color: Colors.lightBlueAccent, fontWeight: FontWeight.bold),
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
                          icon: const Icon(Icons.explore, color: Colors.tealAccent, size: 22),
                          tooltip: 'Open Compass Navigation',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => CompassNavigationScreen.show(context),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.orangeAccent, size: 22),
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
