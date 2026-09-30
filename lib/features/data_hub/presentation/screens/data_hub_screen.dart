import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';

// Markers / Points
import '../../../markers/domain/models/marker_category.dart';
import '../../../markers/domain/models/waypoint.dart';
import '../../../markers/domain/models/field_marking.dart';
import '../../../markers/domain/providers/markers_providers.dart';

// GIS Lines & Areas
import '../../../gis/domain/providers/gis_providers.dart';
import '../../../gis/domain/models/line_feature.dart';
import '../../../gis/domain/models/polygon_feature.dart';
import '../../../gis/domain/models/gis_feature.dart';
import '../../../gis/domain/providers/geometry_editor_provider.dart';
import '../../../gis/presentation/widgets/unified_feature_inspector_sheet.dart';
import '../../../gis/presentation/widgets/export_gis_dialog.dart';
import 'package:geotrack/main.dart';

// Projects
import '../../../projects/domain/providers/project_providers.dart';
import '../../../tracking/data/track_database.dart';
import '../../../map/domain/providers/basemap_provider.dart';

// Tracking
import '../../../tracking/presentation/screens/track_list_screen.dart';

// Tree Mapping
import '../../../tree_mapping/presentation/screens/tree_mapping_history_screen.dart';

// Layers
import '../../../map/domain/providers/imported_layers_provider.dart';

class DataHubScreen extends ConsumerStatefulWidget {
  const DataHubScreen({super.key});

  @override
  ConsumerState<DataHubScreen> createState() => _DataHubScreenState();
}

class _DataHubScreenState extends ConsumerState<DataHubScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  int _pointFilterIndex = 0; // 0: Semua, 1: Titik Survei, 2: Titik Koordinat

  // Selection mode state for Bulk Operations (Phase 3D Hard Requirement #6)
  bool _isSelectionMode = false;
  final Map<String, GisFeature> _selectedFeatures = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _clearSelection() {
    setState(() {
      _isSelectionMode = false;
      _selectedFeatures.clear();
    });
  }

  void _toggleSelection(String key, GisFeature feature) {
    setState(() {
      if (_selectedFeatures.containsKey(key)) {
        _selectedFeatures.remove(key);
        if (_selectedFeatures.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedFeatures[key] = feature;
        _isSelectionMode = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Reset selection state when project changes (Phase 3D Hard Requirement #6)
    ref.listen(activeProjectIdProvider, (prev, next) {
      if (prev != next) {
        _clearSelection();
      }
    });

    final activeProject = ref.watch(activeProjectProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101C2C),
        title: _isSelectionMode
            ? Text(
                '${_selectedFeatures.length} Terpilih',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.tealAccent),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'DATA SURVEI',
                    style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.8, fontSize: 16),
                  ),
                  Text(
                    activeProject.valueOrNull?.name ?? 'Proyek Aktif',
                    style: const TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                ],
              ),
        leading: _isSelectionMode
            ? IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: _clearSelection,
              )
            : null,
        actions: _isSelectionMode
            ? [
                IconButton(
                  icon: const Icon(Icons.share, color: Colors.tealAccent),
                  tooltip: 'Ekspor Terpilih',
                  onPressed: _selectedFeatures.isEmpty
                      ? null
                      : () => ExportGisDialog.show(
                            context,
                            selectedFeatures: _selectedFeatures.values.toList(),
                            title: 'EKSPOR ${_selectedFeatures.length} FITUR',
                          ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  tooltip: 'Hapus Terpilih',
                  onPressed: _selectedFeatures.isEmpty ? null : _confirmBulkDelete,
                ),
              ]
            : [
                IconButton(
                  icon: const Icon(Icons.checklist, color: Colors.white70),
                  tooltip: 'Pilih Banyak',
                  onPressed: () => setState(() => _isSelectionMode = true),
                ),
                IconButton(
                  icon: const Icon(Icons.file_download_outlined, color: Colors.tealAccent),
                  tooltip: 'Ekspor Data GIS Proyek',
                  onPressed: () => ExportGisDialog.show(context),
                ),
              ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: Colors.tealAccent,
          labelColor: Colors.tealAccent,
          unselectedLabelColor: Colors.grey,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(icon: Icon(Icons.location_on, size: 18), text: 'TITIK'),
            Tab(icon: Icon(Icons.show_chart, size: 18), text: 'GARIS'),
            Tab(icon: Icon(Icons.crop_square, size: 18), text: 'AREA'),
            Tab(icon: Icon(Icons.route, size: 18), text: 'TRACK'),
            Tab(icon: Icon(Icons.park, size: 18), text: 'SENSUS AI'),
            Tab(icon: Icon(Icons.layers, size: 18), text: 'LAYER IMPOR'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildPointsTab(),
          _buildLinesTab(),
          _buildAreasTab(),
          _buildTracksTab(),
          const TreeMappingHistoryScreen(),
          _buildLayersTab(),
        ],
      ),
    );
  }

  // ==========================================
  // SUB-TAB 1: TITIK (Field Marks & Waypoints)
  // ==========================================
  Widget _buildPointsTab() {
    final selectedCategory = ref.watch(markerFilterCategoryProvider);
    final markingsAsync = ref.watch(filteredFieldMarkingsProvider);
    final waypointsAsync = ref.watch(filteredWaypointsProvider);

    return Column(
      children: [
        // 1. Search Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            controller: _searchController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Cari nama titik, catatan, kategori...',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
              prefixIcon: const Icon(Icons.search, size: 20, color: Colors.tealAccent),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        ref.read(markerSearchQueryProvider.notifier).state = '';
                        setState(() {});
                      },
                    )
                  : null,
              isDense: true,
              filled: true,
              fillColor: const Color(0xFF141F2C),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
            onChanged: (val) {
              ref.read(markerSearchQueryProvider.notifier).state = val;
              setState(() {});
            },
          ),
        ),

        // 2. Point Type Selector (Semua | Titik Survei | Titik Koordinat)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              _buildTypeFilterChip('Semua', 0),
              const SizedBox(width: 8),
              _buildTypeFilterChip('Titik Survei (GPS)', 1),
              const SizedBox(width: 8),
              _buildTypeFilterChip('Titik Koordinat', 2),
            ],
          ),
        ),

        // 3. Category Filter Chips
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: const Text('Semua Kategori', style: TextStyle(fontSize: 11)),
                  selected: selectedCategory == null,
                  onSelected: (_) {
                    ref.read(markerFilterCategoryProvider.notifier).state = null;
                  },
                ),
              ),
              ...MarkerCategory.values.map((cat) {
                final isSelected = selectedCategory?.toLowerCase() == cat.label.toLowerCase();
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    avatar: Icon(cat.icon, size: 14, color: cat.color),
                    label: Text(cat.label, style: const TextStyle(fontSize: 11)),
                    selected: isSelected,
                    onSelected: (selected) {
                      ref.read(markerFilterCategoryProvider.notifier).state = selected ? cat.label : null;
                    },
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 6),

        // 4. Content List
        Expanded(
          child: Builder(
            builder: (context) {
              final marks = markingsAsync.valueOrNull ?? [];
              final wps = waypointsAsync.valueOrNull ?? [];

              final showMarks = _pointFilterIndex == 0 || _pointFilterIndex == 1;
              final showWps = _pointFilterIndex == 0 || _pointFilterIndex == 2;

              final totalItems = (showMarks ? marks.length : 0) + (showWps ? wps.length : 0);

              if (markingsAsync.isLoading || waypointsAsync.isLoading) {
                return const Center(child: CircularProgressIndicator());
              }

              if (totalItems == 0) {
                return const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.location_off_outlined, size: 48, color: Colors.grey),
                      SizedBox(height: 12),
                      Text('Belum ada data titik survei', style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                );
              }

              return ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                children: [
                  if (showMarks)
                    ...marks.map((m) {
                      final key = 'field_marking_${m.id}';
                      final isSelected = _selectedFeatures.containsKey(key);
                      final cat = m.markerCategory;
                      final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(m.createdAt);
                      final gisFeat = PointGisFeature.fromFieldMarking(m);

                      return Card(
                        color: isSelected ? const Color(0xFF16323E) : const Color(0xFF141F2C),
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(
                            color: isSelected ? Colors.tealAccent : cat.color.withValues(alpha: 0.3),
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: _isSelectionMode
                              ? Checkbox(
                                  value: isSelected,
                                  activeColor: Colors.tealAccent,
                                  checkColor: Colors.black,
                                  onChanged: (_) => _toggleSelection(key, gisFeat),
                                )
                              : CircleAvatar(
                                  backgroundColor: cat.color.withValues(alpha: 0.2),
                                  child: Icon(cat.icon, color: cat.color, size: 18),
                                ),
                          title: Text(
                            m.title,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 2),
                              Text(
                                m.note != null && m.note!.isNotEmpty ? m.note! : '${cat.label} • $dateStr',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: m.note != null ? Colors.white70 : Colors.grey[400], fontSize: 11),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${m.latitude.toStringAsFixed(6)}, ${m.longitude.toStringAsFixed(6)} (GPS)',
                                style: const TextStyle(fontSize: 10.5, color: Colors.tealAccent, fontFamily: 'monospace'),
                              ),
                            ],
                          ),
                          trailing: _isSelectionMode ? null : const Icon(Icons.chevron_right, color: Colors.grey, size: 18),
                          onLongPress: () => _toggleSelection(key, gisFeat),
                          onTap: () {
                            if (_isSelectionMode) {
                              _toggleSelection(key, gisFeat);
                            } else {
                              UnifiedFeatureInspectorSheet.showPoint(context, ref, gisFeat);
                            }
                          },
                        ),
                      );
                    }),
                  if (showWps)
                    ...wps.map((w) {
                      final key = 'waypoint_${w.id}';
                      final isSelected = _selectedFeatures.containsKey(key);
                      final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(w.createdAt);
                      final gisFeat = PointGisFeature.fromWaypoint(w);

                      return Card(
                        color: isSelected ? const Color(0xFF16323E) : const Color(0xFF141F2C),
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(
                            color: isSelected ? Colors.tealAccent : Colors.greenAccent.withValues(alpha: 0.3),
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: _isSelectionMode
                              ? Checkbox(
                                  value: isSelected,
                                  activeColor: Colors.tealAccent,
                                  checkColor: Colors.black,
                                  onChanged: (_) => _toggleSelection(key, gisFeat),
                                )
                              : CircleAvatar(
                                  backgroundColor: Colors.green.withValues(alpha: 0.2),
                                  child: const Icon(Icons.flag, color: Colors.greenAccent, size: 18),
                                ),
                          title: Text(
                            w.name,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 2),
                              Text(
                                w.description != null && w.description!.isNotEmpty
                                    ? w.description!
                                    : 'Waypoint • $dateStr',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: w.description != null ? Colors.white70 : Colors.grey[400], fontSize: 11),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${w.latitude.toStringAsFixed(6)}, ${w.longitude.toStringAsFixed(6)} (Manual)',
                                style: const TextStyle(fontSize: 10.5, color: Colors.lightGreenAccent, fontFamily: 'monospace'),
                              ),
                            ],
                          ),
                          trailing: _isSelectionMode ? null : const Icon(Icons.chevron_right, color: Colors.grey, size: 18),
                          onLongPress: () => _toggleSelection(key, gisFeat),
                          onTap: () {
                            if (_isSelectionMode) {
                              _toggleSelection(key, gisFeat);
                            } else {
                              UnifiedFeatureInspectorSheet.showPoint(context, ref, gisFeat);
                            }
                          },
                        ),
                      );
                    }),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTypeFilterChip(String label, int index) {
    final isSelected = _pointFilterIndex == index;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 11, color: isSelected ? Colors.black87 : Colors.white70)),
      selected: isSelected,
      selectedColor: Colors.tealAccent,
      onSelected: (val) {
        if (val) setState(() => _pointFilterIndex = index);
      },
    );
  }

  // ==========================================
  // SUB-TAB 2: GARIS (Lines / Polylines)
  // ==========================================
  Widget _buildLinesTab() {
    final linesAsync = ref.watch(linesProvider);

    return linesAsync.when(
      data: (lines) {
        if (lines.isEmpty) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.show_chart, size: 48, color: Colors.grey),
                SizedBox(height: 12),
                Text('Belum ada garis survei tersimpan', style: TextStyle(color: Colors.grey)),
                SizedBox(height: 4),
                Text('Gunakan tool "Ukur Jarak" di peta untuk menyimpan garis.',
                    style: TextStyle(color: Colors.white38, fontSize: 11)),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: lines.length,
          itemBuilder: (ctx, i) {
            final line = lines[i];
            final key = 'line_${line.id}';
            final isSelected = _selectedFeatures.containsKey(key);
            final gisFeat = LineGisFeature.fromLine(line);
            final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(line.createdAt);

            return Card(
              color: isSelected ? const Color(0xFF16323E) : const Color(0xFF141F2C),
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: isSelected ? Colors.tealAccent : line.color.withValues(alpha: 0.4),
                  width: isSelected ? 1.5 : 1.0,
                ),
              ),
              child: ListTile(
                dense: true,
                onLongPress: () => _toggleSelection(key, gisFeat),
                onTap: () {
                  if (_isSelectionMode) {
                    _toggleSelection(key, gisFeat);
                  } else {
                    UnifiedFeatureInspectorSheet.showLine(context, ref, line);
                  }
                },
                leading: _isSelectionMode
                    ? Checkbox(
                        value: isSelected,
                        activeColor: Colors.tealAccent,
                        checkColor: Colors.black,
                        onChanged: (_) => _toggleSelection(key, gisFeat),
                      )
                    : Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: line.color.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                          border: Border.all(color: line.color, width: 2),
                        ),
                        child: const Icon(Icons.timeline, color: Colors.white, size: 18),
                      ),
                title: Text(line.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text('${line.formattedLength} • ${line.category}',
                        style: const TextStyle(fontSize: 11, color: Colors.tealAccent, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(dateStr, style: TextStyle(fontSize: 10, color: Colors.grey[400])),
                  ],
                ),
                trailing: _isSelectionMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_location_alt_outlined, color: Colors.tealAccent, size: 20),
                            tooltip: 'Edit Geometri',
                            onPressed: () {
                              ref.read(geometryEditorProvider.notifier).startEditingLine(line);
                              ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map tab
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                            tooltip: 'Hapus Garis',
                            onPressed: () => _confirmDeleteLine(line),
                          ),
                        ],
                      ),
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }

  Future<void> _confirmDeleteLine(LineFeature line) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101C2C),
        title: const Text('Hapus Garis Survei?', style: TextStyle(color: Colors.white)),
        content: Text('Apakah Anda yakin ingin menghapus garis "${line.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('BATAL')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('HAPUS'),
          ),
        ],
      ),
    );

    if (ok == true && line.id != null) {
      final activeProjectId = ref.read(activeProjectIdProvider);
      await TrackDatabase.instance.deleteLineScoped(line.id!, activeProjectId);
      ref.invalidate(linesProvider);
    }
  }

  // ==========================================
  // SUB-TAB 3: AREA (Polygons)
  // ==========================================
  Widget _buildAreasTab() {
    final areasAsync = ref.watch(areasProvider);

    return areasAsync.when(
      data: (areas) {
        if (areas.isEmpty) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.crop_square, size: 48, color: Colors.grey),
                SizedBox(height: 12),
                Text('Belum ada area atau poligon tersimpan', style: TextStyle(color: Colors.grey)),
                SizedBox(height: 4),
                Text('Gunakan tombol "+ POLIGON" di dock peta untuk menggambar area.',
                    style: TextStyle(color: Colors.white38, fontSize: 11)),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: areas.length,
          itemBuilder: (ctx, i) {
            final area = areas[i];
            final key = 'area_${area.id}';
            final isSelected = _selectedFeatures.containsKey(key);
            final gisFeat = PolygonGisFeature.fromPolygon(area);
            final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(area.createdAt);

            return Card(
              color: isSelected ? const Color(0xFF16323E) : const Color(0xFF141F2C),
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: isSelected ? Colors.tealAccent : area.strokeColor.withValues(alpha: 0.5),
                  width: isSelected ? 1.5 : 1.0,
                ),
              ),
              child: ListTile(
                dense: true,
                onLongPress: () => _toggleSelection(key, gisFeat),
                onTap: () {
                  if (_isSelectionMode) {
                    _toggleSelection(key, gisFeat);
                  } else {
                    UnifiedFeatureInspectorSheet.showPolygon(context, ref, area);
                  }
                },
                leading: _isSelectionMode
                    ? Checkbox(
                        value: isSelected,
                        activeColor: Colors.tealAccent,
                        checkColor: Colors.black,
                        onChanged: (_) => _toggleSelection(key, gisFeat),
                      )
                    : Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: area.fillColor,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: area.strokeColor, width: 2),
                        ),
                        child: const Icon(Icons.crop_square, color: Colors.white, size: 18),
                      ),
                title: Text(area.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text('${area.formattedArea} • Keliling: ${area.formattedPerimeter}',
                        style: const TextStyle(fontSize: 11, color: Colors.tealAccent, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text('${area.category} • $dateStr', style: TextStyle(fontSize: 10, color: Colors.grey[400])),
                  ],
                ),
                trailing: _isSelectionMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_location_alt_outlined, color: Colors.tealAccent, size: 20),
                            tooltip: 'Edit Geometri',
                            onPressed: () {
                              ref.read(geometryEditorProvider.notifier).startEditingPolygon(area);
                              ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map tab
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                            tooltip: 'Hapus Poligon',
                            onPressed: () => _confirmDeleteArea(area),
                          ),
                        ],
                      ),
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }

  Future<void> _confirmDeleteArea(PolygonFeature area) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101C2C),
        title: const Text('Hapus Area Poligon?', style: TextStyle(color: Colors.white)),
        content: Text('Apakah Anda yakin ingin menghapus area "${area.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('BATAL')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('HAPUS'),
          ),
        ],
      ),
    );

    if (ok == true && area.id != null) {
      final activeProjectId = ref.read(activeProjectIdProvider);
      await TrackDatabase.instance.deleteAreaScoped(area.id!, activeProjectId);
      ref.invalidate(areasProvider);
    }
  }

  // ==========================================
  // BULK DELETE OPERATION (PHASE 3D)
  // ==========================================
  Future<void> _confirmBulkDelete() async {
    final count = _selectedFeatures.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101C2C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.redAccent, width: 1.2),
        ),
        title: const Text('Hapus Fitur Terpilih?', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Text(
          'Apakah Anda yakin ingin menghapus $count fitur survei terpilih dari proyek aktif? Tindakan ini tidak dapat dibatalkan.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('BATAL', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('HAPUS SEMUA', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (ok == true) {
      final activeProjectId = ref.read(activeProjectIdProvider);
      final db = TrackDatabase.instance;

      final wpIds = <int>[];
      final fmIds = <int>[];
      final lineIds = <int>[];
      final areaIds = <int>[];

      for (final entry in _selectedFeatures.entries) {
        final feat = entry.value;
        if (feat is PointGisFeature) {
          if (feat.isWaypoint && feat.underlyingWaypoint?.id != null) {
            wpIds.add(feat.underlyingWaypoint!.id!);
          } else if (feat.underlyingFieldMarking?.id != null) {
            fmIds.add(feat.underlyingFieldMarking!.id!);
          }
        } else if (feat is LineGisFeature && feat.underlyingLine.id != null) {
          lineIds.add(feat.underlyingLine.id!);
        } else if (feat is PolygonGisFeature && feat.underlyingPolygon.id != null) {
          areaIds.add(feat.underlyingPolygon.id!);
        }
      }

      if (wpIds.isNotEmpty) await db.bulkDeleteWaypoints(wpIds, activeProjectId);
      if (fmIds.isNotEmpty) await db.bulkDeleteFieldMarkings(fmIds, activeProjectId);
      if (lineIds.isNotEmpty) await db.bulkDeleteLines(lineIds, activeProjectId);
      if (areaIds.isNotEmpty) await db.bulkDeleteAreas(areaIds, activeProjectId);

      // Invalidate all providers
      ref.invalidate(waypointsProvider);
      ref.invalidate(fieldMarkingsProvider);
      ref.invalidate(linesProvider);
      ref.invalidate(areasProvider);

      _clearSelection();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.teal.shade800,
            content: Text('Berhasil menghapus $count fitur survei.'),
          ),
        );
      }
    }
  }

  // ==========================================
  // SUB-TAB 4: TRACK
  // ==========================================
  Widget _buildTracksTab() {
    return const TrackListScreen();
  }

  // ==========================================
  // SUB-TAB 6: LAYER IMPOR
  // ==========================================
  Widget _buildLayersTab() {
    final importedLayersAsync = ref.watch(importedLayersProvider);

    return importedLayersAsync.when(
      data: (layers) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${layers.length} Layer Terpasang',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70),
                  ),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Impor Layer', style: TextStyle(fontSize: 11)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    ),
                    onPressed: () => _pickAndImportFile(context, ref),
                  ),
                ],
              ),
            ),
            Expanded(
              child: layers.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.layers_clear_outlined, size: 48, color: Colors.grey),
                          SizedBox(height: 12),
                          Text('Belum ada layer yang diimpor', style: TextStyle(color: Colors.grey)),
                          SizedBox(height: 4),
                          Text('Mendukung KML, KMZ, GeoJSON, GeoPDF, dan Shapefile ZIP.',
                              style: TextStyle(color: Colors.white38, fontSize: 11)),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: layers.length,
                      itemBuilder: (ctx, i) {
                        final l = layers[i];
                        final isMissing = l.hasMissingFile;
                        final isGeoPdf = l.isGeoPdf;
                        final countStr = isGeoPdf
                            ? 'Hal. ${(l.pageIndex ?? 0) + 1} • ${l.crs ?? "Georeferenced"}'
                            : '${l.polygonCount} poly • ${l.lineCount} lines • ${l.pointCount} pts';

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141F2C),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isMissing
                                  ? Colors.redAccent.withValues(alpha: 0.5)
                                  : (l.isVisible
                                      ? (isGeoPdf ? Colors.amberAccent : (l.color ?? Colors.tealAccent))
                                      : Colors.white12),
                              width: 1,
                            ),
                          ),
                          child: ListTile(
                            dense: true,
                            leading: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: (l.color ?? Colors.teal).withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                isGeoPdf ? Icons.picture_as_pdf : Icons.polyline,
                                color: l.color ?? (isGeoPdf ? Colors.amberAccent : Colors.tealAccent),
                                size: 18,
                              ),
                            ),
                            title: Text(l.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text('${l.fileType.toUpperCase()} • $countStr • z:${l.zIndex}',
                                style: TextStyle(color: Colors.grey[400], fontSize: 10.5)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Switch(
                                  value: l.isVisible,
                                  onChanged: (_) {
                                    if (l.id != null) {
                                      ref.read(importedLayersProvider.notifier).toggleVisibility(l.id!);
                                    }
                                  },
                                  activeThumbColor: isGeoPdf ? Colors.amberAccent : (l.color ?? Colors.tealAccent),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                                  onPressed: () async {
                                    if (l.id != null) {
                                      await ref.read(importedLayersProvider.notifier).deleteLayer(l.id!);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }

  Future<void> _pickAndImportFile(BuildContext context, WidgetRef ref) async {
    final result = await FilePicker.pickFiles(type: FileType.any);
    if (result != null && result.files.single.path != null) {
      final path = result.files.single.path!;
      if (path.toLowerCase().endsWith('.mbtiles')) {
        final success = await ref.read(basemapProvider.notifier).loadMbtiles(path);
        if (context.mounted) {
          if (success) {
            final state = ref.read(basemapProvider);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: Colors.teal.shade800,
                content: Text('Berhasil memuat Offline Basemap: "${state.activeMbtilesName}" (${state.formattedFileSize})'),
              ),
            );
          } else {
            final err = ref.read(basemapProvider).errorMessage ?? 'Format file MBTiles tidak valid atau korup';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: Colors.redAccent,
                content: Text(err),
              ),
            );
          }
        }
        return;
      }

      try {
        final layer = await ref.read(importedLayersProvider.notifier).importFile(path);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.teal.shade800,
              content: Text('Berhasil mengimpor "${layer.name}" (${layer.totalFeatureCount} fitur)!'),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.redAccent,
              content: Text('Gagal import: $e'),
            ),
          );
        }
      }
    }
  }
}
