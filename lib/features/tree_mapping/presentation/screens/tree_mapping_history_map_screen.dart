import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../domain/models/tree_mapping_record.dart';
import '../../domain/models/tree_mapping_session.dart';
import '../../domain/models/tree_side_classification.dart';
import '../providers/tree_mapping_providers.dart';
import '../widgets/tree_info_panel.dart';
import '../../../map/presentation/widgets/fallback_tile_provider.dart';

/// Screen displaying all counted trees and user trajectory from SQLite for a specific session.
class TreeMappingHistoryMapScreen extends ConsumerStatefulWidget {
  final String sessionId;
  final TreeMappingSession? session;

  const TreeMappingHistoryMapScreen({
    super.key,
    required this.sessionId,
    this.session,
  });

  @override
  ConsumerState<TreeMappingHistoryMapScreen> createState() =>
      _TreeMappingHistoryMapScreenState();
}

class _TreeMappingHistoryMapScreenState
    extends ConsumerState<TreeMappingHistoryMapScreen> {
  final MapController _mapController = MapController();
  List<TreeMappingRecord> _allTrees = [];
  TreeMappingSession? _session;
  bool _isLoading = true;
  String? _filterSide; // null = all, 'left', 'right'
  TreeMappingRecord? _selectedTree;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final repo = ref.read(treeMappingRepositoryProvider);
      final trees = await repo.getSessionRecords(widget.sessionId);
      _session ??= await repo.getSession(widget.sessionId);

      if (mounted) {
        setState(() {
          _allTrees = trees;
          _isLoading = false;
        });

        // Auto-fit bounds if records exist
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fitMapToBounds();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memuat riwayat: $e')),
        );
      }
    }
  }

  void _fitMapToBounds() {
    if (_allTrees.isEmpty) return;
    final points = _allTrees.map((t) => LatLng(t.latitude, t.longitude)).toList();
    if (points.isEmpty) return;

    if (points.length == 1) {
      _mapController.move(points.first, 18.0);
      return;
    }

    final bounds = LatLngBounds.fromPoints(points);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.all(48.0),
      ),
    );
  }

  List<TreeMappingRecord> get _filteredTrees {
    if (_filterSide == null) return _allTrees;
    return _allTrees.where((t) => t.side.name == _filterSide).toList();
  }

  List<LatLng> get _trajectoryPoints {
    return _allTrees
        .where((t) => t.deviceLatitude != 0 && t.deviceLongitude != 0)
        .map((t) => LatLng(t.deviceLatitude, t.deviceLongitude))
        .toList();
  }

  int get _leftCount => _allTrees.where((t) => t.side == TreeSide.left).length;
  int get _rightCount => _allTrees.where((t) => t.side == TreeSide.right).length;

  @override
  Widget build(BuildContext context) {
    final initialCenter = _allTrees.isNotEmpty
        ? LatLng(_allTrees.first.latitude, _allTrees.first.longitude)
        : const LatLng(3.5951, 98.6722);

    return Scaffold(
      backgroundColor: const Color(0xFF0A121D),
      body: Stack(
        children: [
          // 1. FlutterMap View
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: 18.0,
              maxZoom: 22.0,
              minZoom: 3.0,
              onTap: (_, _) {
                if (_selectedTree != null) {
                  setState(() => _selectedTree = null);
                }
              },
            ),
            children: [
              // Base Map Layer (Offline-friendly OpenStreetMap with Persistent Cache)
              TileLayer(
                tileProvider: FallbackTileProvider(
                  sourceId: 'osm',
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgent: FallbackTileProvider.canonicalUserAgent,
                ),
                maxZoom: 22,
              ),

              // Harvester Trajectory Polyline
              if (_trajectoryPoints.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _trajectoryPoints,
                      strokeWidth: 3.5,
                      color: Colors.white.withValues(alpha: 0.7),
                      strokeCap: StrokeCap.round,
                    ),
                  ],
                ),

              // Counted Palm Tree Markers
              MarkerLayer(
                markers: _filteredTrees.map((tree) {
                  final isLeft = tree.side == TreeSide.left;
                  final isSelected = _selectedTree?.id == tree.id;
                  final markerColor = isLeft ? Colors.cyanAccent : Colors.amberAccent;

                  return Marker(
                    point: LatLng(tree.latitude, tree.longitude),
                    width: isSelected ? 68 : 52,
                    height: isSelected ? 68 : 52,
                    alignment: Alignment.center,
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _selectedTree = tree);
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xDD0A121D),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isSelected ? Colors.white : markerColor,
                                width: isSelected ? 2 : 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: markerColor.withValues(alpha: 0.4),
                                  blurRadius: isSelected ? 8 : 4,
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '🌴',
                                  style: TextStyle(fontSize: isSelected ? 12 : 10),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  tree.trackId,
                                  style: TextStyle(
                                    color: markerColor,
                                    fontSize: isSelected ? 10 : 8.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.location_on,
                            color: isSelected ? Colors.white : markerColor,
                            size: isSelected ? 22 : 18,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),

          // 2. Loading Indicator
          if (_isLoading)
            Container(
              color: Colors.black45,
              child: const Center(
                child: CircularProgressIndicator(color: Colors.tealAccent),
              ),
            ),

          // 3. Top Header Bar & Stats Pill
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 12,
            right: 12,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xEE101C2C),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white24),
                        ),
                        child: const Icon(Icons.arrow_back,
                            color: Colors.white, size: 20),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xEE101C2C),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: Colors.tealAccent.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.park,
                              color: Colors.tealAccent, size: 16),
                          const SizedBox(width: 8),
                          Text(
                            'PETA HASIL SENSUS (${_allTrees.length} POKOK)',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: _fitMapToBounds,
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xEE101C2C),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.5)),
                        ),
                        child: const Icon(Icons.center_focus_strong,
                            color: Colors.tealAccent, size: 20),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Row Filter Chips
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _filterChip(
                      label: 'Semua (${_allTrees.length})',
                      isSelected: _filterSide == null,
                      color: Colors.tealAccent,
                      onTap: () => setState(() => _filterSide = null),
                    ),
                    const SizedBox(width: 8),
                    _filterChip(
                      label: 'Kiri ($_leftCount)',
                      isSelected: _filterSide == 'left',
                      color: Colors.cyanAccent,
                      onTap: () => setState(() => _filterSide = 'left'),
                    ),
                    const SizedBox(width: 8),
                    _filterChip(
                      label: 'Kanan ($_rightCount)',
                      isSelected: _filterSide == 'right',
                      color: Colors.amberAccent,
                      onTap: () => setState(() => _filterSide = 'right'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 4. Tree Detail Bottom Sheet
          if (_selectedTree != null)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: TreeInfoPanel(
                record: _selectedTree!,
                onClose: () => setState(() => _selectedTree = null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: 0.25)
              : const Color(0xDD101C2C),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? color : Colors.white24,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? color : Colors.white70,
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
