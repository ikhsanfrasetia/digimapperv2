import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

    final pos = currentLocationAsync.valueOrNull;
    final isTracking = trackingStats.status == TrackingStatus.recording;
    final isPaused = trackingStats.status == TrackingStatus.paused;
    final lastPoint = trackingStats.points.isNotEmpty ? trackingStats.points.last : null;

    final double? lat = isTracking && lastPoint != null
        ? lastPoint.latitude
        : pos?.latitude;
    final double? lon = isTracking && lastPoint != null
        ? lastPoint.longitude
        : pos?.longitude;

    final double accuracy = trackingStats.currentAccuracy > 0
        ? trackingStats.currentAccuracy
        : (pos?.accuracy ?? 0.0);

    const String modeBadge = 'GPS';

    final String satRatioText = gnssData != null && gnssData.satellitesVisible > 0
        ? '${gnssData.satellitesUsedInFix}/${gnssData.satellitesVisible}'
        : '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 540;

        // Project Selector Dropdown Button [ ACTIVE PROJECT ▼ ]
        Widget buildProjectSelector({bool isExpanded = false}) {
          final content = InkWell(
            onTap: () => ProjectSelectorSheet.show(context),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: isExpanded ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  const Icon(Icons.folder_shared_outlined, color: Colors.tealAccent, size: 16),
                  const SizedBox(width: 5),
                  Flexible(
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
          );

          if (isExpanded) {
            return Expanded(child: content);
          }
          return ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: content,
          );
        }

        // Compact GNSS Pill (Clickable -> Opens GNSS Dashboard)
        Widget buildGnssPill() {
          return InkWell(
            onTap: () => GnssDashboardScreen.show(context),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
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
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    accuracy > 0 ? '±${accuracy.toStringAsFixed(1)}m' : 'GNSS',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (isTracking && modeBadge.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        modeBadge,
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }

        // Compact Coordinate Pill (Clickable -> Copies WGS84 coordinates to clipboard)
        Widget buildCoordinatePill({bool isFlexible = false}) {
          final content = InkWell(
            onTap: () => _copyCoordinates(context, lat, lon),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.copy, size: 11, color: Colors.tealAccent),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      lat != null && lon != null
                          ? '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}'
                          : 'No GPS',
                      style: TextStyle(
                        color: lat != null && lon != null ? Colors.white : Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'monospace',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          );

          if (isFlexible) {
            return Flexible(child: content);
          }
          return content;
        }

        // Action icons (Folder & More Menu)
        Widget buildActionButtons() {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.folder_open, size: 18, color: Colors.white70),
                tooltip: 'Buka Layer / Vektor',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: onPickMap,
              ),
              IconButton(
                icon: const Icon(Icons.more_vert, size: 18, color: Colors.white70),
                tooltip: 'Menu Peta',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: onOpenMenu,
              ),
            ],
          );
        }

        return Container(
          padding: EdgeInsets.symmetric(horizontal: isNarrow ? 8 : 10, vertical: isNarrow ? 4 : 4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.88),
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
          child: isNarrow
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Tier 1: Project Selector <---> Action Icons
                    Row(
                      children: [
                        buildProjectSelector(isExpanded: true),
                        buildActionButtons(),
                      ],
                    ),
                    const Divider(height: 6, thickness: 0.5, color: Colors.white12),
                    // Tier 2: GNSS Pill | Coordinate Pill
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        buildGnssPill(),
                        Container(width: 1, height: 14, color: Colors.white24),
                        buildCoordinatePill(isFlexible: true),
                      ],
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buildProjectSelector(),
                    const SizedBox(width: 6),
                    Container(width: 1, height: 18, color: Colors.white24),
                    const SizedBox(width: 6),
                    buildGnssPill(),
                    const SizedBox(width: 4),
                    Container(width: 1, height: 18, color: Colors.white24),
                    const SizedBox(width: 4),
                    buildCoordinatePill(),
                    const SizedBox(width: 4),
                    buildActionButtons(),
                  ],
                ),
        );
      },
    );
  }

  void _copyCoordinates(BuildContext context, double? lat, double? lon) {
    if (lat == null || lon == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lokasi GPS belum tersedia'),
          backgroundColor: Colors.orangeAccent,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final formatted = '${lat.toStringAsFixed(6)}, ${lon.toStringAsFixed(6)}';
    Clipboard.setData(ClipboardData(text: formatted));

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Koordinat disalin: $formatted'),
        backgroundColor: Colors.teal.shade800,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }
}

