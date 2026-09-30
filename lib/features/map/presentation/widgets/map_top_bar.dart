import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/map/presentation/screens/map_screen.dart';
import 'package:geotrack/features/gnss/domain/providers/gnss_providers.dart';
import 'package:geotrack/features/gnss/presentation/screens/gnss_dashboard_screen.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/presentation/widgets/project_selector_sheet.dart';

class MapTopBar extends ConsumerWidget {
  final VoidCallback onOpenMenu;
  final VoidCallback onPickMap;

  const MapTopBar({
    super.key,
    required this.onOpenMenu,
    required this.onPickMap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProject = ref.watch(activeProjectProvider).valueOrNull;
    final trackingStats = ref.watch(trackingStatsProvider);
    final currentLocationAsync = ref.watch(currentLocationProvider);
    final gnssData = ref.watch(gnssStatusProvider).valueOrNull;

    final double accuracy = trackingStats.currentAccuracy > 0
        ? trackingStats.currentAccuracy
        : (currentLocationAsync.valueOrNull?.accuracy ?? 0.0);

    const String modeBadge = 'GPS';

    final bool isTracking = trackingStats.status == TrackingStatus.recording;
    final bool isPaused = trackingStats.status == TrackingStatus.paused;

    final String satRatioText = gnssData != null && gnssData.satellitesVisible > 0
        ? '${gnssData.satellitesUsedInFix}/${gnssData.satellitesVisible}'
        : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Project Selector Dropdown Button [ ACTIVE PROJECT ▼ ]
          InkWell(
            onTap: () => ProjectSelectorSheet.show(context),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.folder_shared_outlined, color: Colors.tealAccent, size: 16),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 100),
                    child: Text(
                      activeProject?.name ?? 'Proyek',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_drop_down, color: Colors.tealAccent, size: 18),
                ],
              ),
            ),
          ),

          const SizedBox(width: 6),
          Container(width: 1, height: 18, color: Colors.white24),
          const SizedBox(width: 6),

          // Compact GNSS Pill (Clickable -> Opens GNSS Dashboard)
          InkWell(
            onTap: () => GnssDashboardScreen.show(context),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isTracking
                          ? Colors.greenAccent
                          : (isPaused ? Colors.amberAccent : Colors.lightBlueAccent),
                      boxShadow: [
                        BoxShadow(
                          color: isTracking
                              ? Colors.greenAccent.withValues(alpha: 0.8)
                              : Colors.lightBlueAccent.withValues(alpha: 0.5),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (satRatioText.isNotEmpty) ...[
                    Text(
                      satRatioText,
                      style: const TextStyle(
                        color: Colors.tealAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    accuracy > 0 ? '±${accuracy.toStringAsFixed(1)}m' : 'GNSS',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (isTracking && modeBadge.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        modeBadge,
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),

          // Action icons
          IconButton(
            icon: const Icon(Icons.folder_open, size: 18, color: Colors.white70),
            tooltip: 'Load Map/Vector',
            visualDensity: VisualDensity.compact,
            onPressed: onPickMap,
          ),
          IconButton(
            icon: const Icon(Icons.more_vert, size: 18, color: Colors.white70),
            tooltip: 'Menu',
            visualDensity: VisualDensity.compact,
            onPressed: onOpenMenu,
          ),
        ],
      ),
    );
  }
}

