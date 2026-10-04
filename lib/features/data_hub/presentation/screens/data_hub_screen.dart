import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';

// Markers / Points
import '../../../markers/domain/models/marker_category.dart';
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


// Layers
import '../../../map/domain/providers/imported_layers_provider.dart';

class DataHubScreen extends ConsumerStatefulWidget {
  const DataHubScreen({super.key});

  static const Color _bgCanvas = Color(0xFFF8FAFC);
  static const Color _surfaceCard = Colors.white;
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const Color _textSupporting = Color(0xFF475569);
  static const Color _borderSlate = Color(0xFFE2E8F0);
  static const Color _primaryEmerald = Color(0xFF10B981);
  static const Color _softEmerald = Color(0xFFECFDF5);
  static const Color _darkEmerald = Color(0xFF047857);
  static const Color _dangerRed = Color(0xFFEF4444);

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
    _tabController = TabController(length: 5, vsync: this);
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
      backgroundColor: DataHubScreen._bgCanvas,
      appBar: AppBar(
        toolbarHeight: 68,
        centerTitle: true,
        backgroundColor: _isSelectionMode ? DataHubScreen._softEmerald : Colors.white,
        foregroundColor: DataHubScreen._textPrimary,
        elevation: 0,
        shape: const Border(
          bottom: BorderSide(color: DataHubScreen._borderSlate, width: 1),
        ),
        title: _isSelectionMode
            ? FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${_selectedFeatures.length} Terpilih',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 22,
                    color: Color(0xFF065F46),
                    letterSpacing: -0.3,
                  ),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'DATA SURVEI',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 24,
                        letterSpacing: -0.5,
                        color: DataHubScreen._textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      activeProject.valueOrNull?.name ?? 'Proyek Aktif',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: DataHubScreen._textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
        leading: _isSelectionMode
            ? IconButton(
                icon: const Icon(Icons.close, color: DataHubScreen._textPrimary),
                onPressed: _clearSelection,
              )
            : null,
        actions: _isSelectionMode
            ? [
                IconButton(
                  icon: const Icon(Icons.share_outlined, color: DataHubScreen._primaryEmerald),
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
                  icon: const Icon(Icons.delete_outline, color: DataHubScreen._dangerRed),
                  tooltip: 'Hapus Terpilih',
                  onPressed: _selectedFeatures.isEmpty ? null : _confirmBulkDelete,
                ),
              ]
            : [
                IconButton(
                  icon: const Icon(Icons.checklist, color: DataHubScreen._textSupporting),
                  tooltip: 'Pilih Banyak',
                  onPressed: () => setState(() => _isSelectionMode = true),
                ),
                IconButton(
                  icon: const Icon(Icons.file_download_outlined, color: DataHubScreen._primaryEmerald),
                  tooltip: 'Ekspor Data GIS Proyek',
                  onPressed: () => ExportGisDialog.show(context),
                ),
              ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(50),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: DataHubScreen._borderSlate, width: 1),
              ),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: false,
              indicatorSize: TabBarIndicatorSize.label,
              indicatorColor: DataHubScreen._primaryEmerald,
              indicatorWeight: 2.5,
              labelColor: DataHubScreen._primaryEmerald,
              unselectedLabelColor: DataHubScreen._textSecondary,
              labelPadding: const EdgeInsets.symmetric(horizontal: 2),
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 10.5,
                letterSpacing: -0.2,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 10.5,
                letterSpacing: -0.2,
              ),
              dividerColor: Colors.transparent,
              tabs: const [
                Tab(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.location_on_outlined, size: 18),
                      SizedBox(height: 2),
                      Text('TITIK', maxLines: 1, softWrap: false),
                    ],
                  ),
                ),
                Tab(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.show_chart, size: 18),
                      SizedBox(height: 2),
                      Text('GARIS', maxLines: 1, softWrap: false),
                    ],
                  ),
                ),
                Tab(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.crop_square, size: 18),
                      SizedBox(height: 2),
                      Text('AREA', maxLines: 1, softWrap: false),
                    ],
                  ),
                ),
                Tab(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.route_outlined, size: 18),
                      SizedBox(height: 2),
                      Text('TRACK', maxLines: 1, softWrap: false),
                    ],
                  ),
                ),
                Tab(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.layers_outlined, size: 18),
                      SizedBox(height: 2),
                      Text('LAYER IMPOR', maxLines: 1, softWrap: false),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildPointsTab(),
          _buildLinesTab(),
          _buildAreasTab(),
          _buildTracksTab(),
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

    final int activeFilterCount =
        (_pointFilterIndex != 0 ? 1 : 0) +
        (selectedCategory != null ? 1 : 0);

    return Column(
      children: [
        // 1. Search Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Container(
            decoration: BoxDecoration(
              color: DataHubScreen._surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: DataHubScreen._borderSlate),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x04000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: TextField(
              controller: _searchController,
              style: const TextStyle(color: DataHubScreen._textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Cari nama titik, catatan, kategori...',
                hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                prefixIcon: const Icon(Icons.search, size: 19, color: DataHubScreen._textSecondary),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18, color: DataHubScreen._textSecondary),
                        onPressed: () {
                          _searchController.clear();
                          ref.read(markerSearchQueryProvider.notifier).state = '';
                          setState(() {});
                        },
                      )
                    : null,
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: InputBorder.none,
              ),
              onChanged: (val) {
                ref.read(markerSearchQueryProvider.notifier).state = val;
                setState(() {});
              },
            ),
          ),
        ),

        // 2. Filter Button (Summary Badge)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: () => _showPointFilterSheet(context),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
                decoration: BoxDecoration(
                  color: activeFilterCount > 0 ? DataHubScreen._softEmerald : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: activeFilterCount > 0 ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x04000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.tune,
                      size: 15,
                      color: activeFilterCount > 0 ? DataHubScreen._primaryEmerald : DataHubScreen._textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      activeFilterCount > 0 ? 'Filter ($activeFilterCount)' : 'Filter',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: activeFilterCount > 0 ? FontWeight.bold : FontWeight.w600,
                        color: activeFilterCount > 0 ? DataHubScreen._darkEmerald : DataHubScreen._textSupporting,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // 3. Content List
        Expanded(
          child: Builder(
            builder: (context) {
              final marks = markingsAsync.valueOrNull ?? [];
              final wps = waypointsAsync.valueOrNull ?? [];

              final showMarks = _pointFilterIndex == 0 || _pointFilterIndex == 1;
              final showWps = _pointFilterIndex == 0 || _pointFilterIndex == 2;

              final totalItems = (showMarks ? marks.length : 0) + (showWps ? wps.length : 0);

              if (markingsAsync.isLoading || waypointsAsync.isLoading) {
                return const Center(
                  child: CircularProgressIndicator(color: DataHubScreen._primaryEmerald),
                );
              }

              if (totalItems == 0) {
                return const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.location_off_outlined, size: 48, color: Color(0xFF94A3B8)),
                      SizedBox(height: 12),
                      Text(
                        'Belum ada data titik survei',
                        style: TextStyle(color: DataHubScreen._textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                );
              }

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  if (showMarks)
                    ...marks.map((m) {
                      final key = 'field_marking_${m.id}';
                      final isSelected = _selectedFeatures.containsKey(key);
                      final cat = m.markerCategory;
                      final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(m.createdAt);
                      final gisFeat = PointGisFeature.fromFieldMarking(m);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isSelected ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                            width: isSelected ? 1.5 : 1.0,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x04000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          leading: _isSelectionMode
                              ? Checkbox(
                                  value: isSelected,
                                  activeColor: DataHubScreen._primaryEmerald,
                                  checkColor: Colors.white,
                                  side: BorderSide(
                                    color: isSelected ? DataHubScreen._primaryEmerald : const Color(0xFF94A3B8),
                                    width: 1.5,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  onChanged: (_) => _toggleSelection(key, gisFeat),
                                )
                              : Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: cat.color.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: cat.color.withValues(alpha: 0.25)),
                                  ),
                                  child: Icon(cat.icon, color: cat.color, size: 18),
                                ),
                          title: Text(
                            m.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: DataHubScreen._textPrimary,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 3),
                              Text(
                                m.note != null && m.note!.isNotEmpty ? m.note! : '${cat.label} • $dateStr',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: m.note != null ? DataHubScreen._textSupporting : DataHubScreen._textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${m.latitude.toStringAsFixed(6)}, ${m.longitude.toStringAsFixed(6)} · GPS',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: DataHubScreen._darkEmerald,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          trailing: _isSelectionMode
                              ? null
                              : const Icon(Icons.chevron_right, color: Color(0xFF94A3B8), size: 18),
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

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isSelected ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                            width: isSelected ? 1.5 : 1.0,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x04000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          leading: _isSelectionMode
                              ? Checkbox(
                                  value: isSelected,
                                  activeColor: DataHubScreen._primaryEmerald,
                                  checkColor: Colors.white,
                                  side: BorderSide(
                                    color: isSelected ? DataHubScreen._primaryEmerald : const Color(0xFF94A3B8),
                                    width: 1.5,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  onChanged: (_) => _toggleSelection(key, gisFeat),
                                )
                              : Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.25)),
                                  ),
                                  child: const Icon(Icons.flag, color: Color(0xFF16A34A), size: 18),
                                ),
                          title: Text(
                            w.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: DataHubScreen._textPrimary,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 3),
                              Text(
                                w.description != null && w.description!.isNotEmpty
                                    ? w.description!
                                    : 'Waypoint • $dateStr',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: w.description != null ? DataHubScreen._textSupporting : DataHubScreen._textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${w.latitude.toStringAsFixed(6)}, ${w.longitude.toStringAsFixed(6)} · Manual',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF16A34A),
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          trailing: _isSelectionMode
                              ? null
                              : const Icon(Icons.chevron_right, color: Color(0xFF94A3B8), size: 18),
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

  void _showPointFilterSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, modalSetState) => Consumer(
          builder: (context, ref, _) {
            final selectedCategory = ref.watch(markerFilterCategoryProvider);

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.8,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
                    // Drag Handle
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(top: 12, bottom: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),

                    // Header
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Filter Data Titik',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: DataHubScreen._textPrimary,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 20, color: DataHubScreen._textSecondary),
                            onPressed: () => Navigator.pop(ctx),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            tooltip: 'Tutup',
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: DataHubScreen._borderSlate),

                    // Body Filter Options
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Section 1: JENIS DATA
                            const Text(
                              'JENIS DATA',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: DataHubScreen._textSecondary,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _buildTypeFilterChipModal('Semua', 0, modalSetState),
                                _buildTypeFilterChipModal('Titik Survei (GPS)', 1, modalSetState),
                                _buildTypeFilterChipModal('Titik Koordinat', 2, modalSetState),
                              ],
                            ),
                            const SizedBox(height: 20),

                            // Section 2: KATEGORI
                            const Text(
                              'KATEGORI',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: DataHubScreen._textSecondary,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilterChip(
                                  label: const Text('Semua Kategori'),
                                  selected: selectedCategory == null,
                                  onSelected: (_) {
                                    ref.read(markerFilterCategoryProvider.notifier).state = null;
                                  },
                                  backgroundColor: Colors.white,
                                  selectedColor: DataHubScreen._softEmerald,
                                  labelStyle: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: selectedCategory == null ? FontWeight.bold : FontWeight.w500,
                                    color: selectedCategory == null ? DataHubScreen._darkEmerald : DataHubScreen._textSupporting,
                                  ),
                                  side: BorderSide(
                                    color: selectedCategory == null ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                                  ),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                ...MarkerCategory.values.map((cat) {
                                  final isSelected = selectedCategory?.toLowerCase() == cat.label.toLowerCase();
                                  return FilterChip(
                                    avatar: Icon(cat.icon, size: 14, color: cat.color),
                                    label: Text(cat.label),
                                    selected: isSelected,
                                    onSelected: (selected) {
                                      ref.read(markerFilterCategoryProvider.notifier).state = selected ? cat.label : null;
                                    },
                                    backgroundColor: Colors.white,
                                    selectedColor: DataHubScreen._softEmerald,
                                    labelStyle: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                      color: isSelected ? DataHubScreen._darkEmerald : DataHubScreen._textSupporting,
                                    ),
                                    side: BorderSide(
                                      color: isSelected ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                                    ),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  );
                                }),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Bottom Button: TUTUP
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: DataHubScreen._primaryEmerald,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text(
                            'TUTUP',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.5),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTypeFilterChipModal(String label, int index, StateSetter modalSetState) {
    final isSelected = _pointFilterIndex == index;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          color: isSelected ? DataHubScreen._darkEmerald : DataHubScreen._textSupporting,
        ),
      ),
      selected: isSelected,
      backgroundColor: Colors.white,
      selectedColor: DataHubScreen._softEmerald,
      side: BorderSide(
        color: isSelected ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onSelected: (val) {
        if (val) {
          setState(() => _pointFilterIndex = index);
          modalSetState(() {});
        }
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
                Icon(Icons.show_chart, size: 48, color: Color(0xFF94A3B8)),
                SizedBox(height: 12),
                Text(
                  'Belum ada garis survei tersimpan',
                  style: TextStyle(color: DataHubScreen._textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                ),
                SizedBox(height: 4),
                Text(
                  'Gunakan tool "Ukur Jarak" di peta untuk menyimpan garis.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: lines.length,
          itemBuilder: (ctx, i) {
            final line = lines[i];
            final key = 'line_${line.id}';
            final isSelected = _selectedFeatures.containsKey(key);
            final gisFeat = LineGisFeature.fromLine(line);
            final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(line.createdAt);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                  width: isSelected ? 1.5 : 1.0,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x04000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
                        activeColor: DataHubScreen._primaryEmerald,
                        checkColor: Colors.white,
                        side: BorderSide(
                          color: isSelected ? DataHubScreen._primaryEmerald : const Color(0xFF94A3B8),
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                        onChanged: (_) => _toggleSelection(key, gisFeat),
                      )
                    : Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: line.color.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                          border: Border.all(color: line.color, width: 2),
                        ),
                        child: Icon(Icons.timeline, color: line.color, size: 18),
                      ),
                title: Text(
                  line.name,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: DataHubScreen._textPrimary),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 3),
                    Text(
                      '${line.formattedLength} • ${line.category}',
                      style: const TextStyle(fontSize: 11, color: DataHubScreen._darkEmerald, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(dateStr, style: const TextStyle(fontSize: 10.5, color: DataHubScreen._textSecondary)),
                  ],
                ),
                trailing: _isSelectionMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_location_alt_outlined, color: DataHubScreen._primaryEmerald, size: 20),
                            tooltip: 'Edit Geometri',
                            onPressed: () {
                              ref.read(geometryEditorProvider.notifier).startEditingLine(line);
                              ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map tab
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: DataHubScreen._dangerRed, size: 20),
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
      loading: () => const Center(child: CircularProgressIndicator(color: DataHubScreen._primaryEmerald)),
      error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: DataHubScreen._dangerRed))),
    );
  }

  Future<void> _confirmDeleteLine(LineFeature line) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Hapus Garis Survei?', style: TextStyle(color: DataHubScreen._textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text('Apakah Anda yakin ingin menghapus garis "${line.name}"?', style: const TextStyle(color: DataHubScreen._textSecondary, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('BATAL', style: TextStyle(color: DataHubScreen._textSecondary, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: DataHubScreen._dangerRed,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('HAPUS', style: TextStyle(fontWeight: FontWeight.bold)),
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
                Icon(Icons.crop_square, size: 48, color: Color(0xFF94A3B8)),
                SizedBox(height: 12),
                Text(
                  'Belum ada area atau poligon tersimpan',
                  style: TextStyle(color: DataHubScreen._textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                ),
                SizedBox(height: 4),
                Text(
                  'Gunakan tombol "+ POLIGON" di dock peta untuk menggambar area.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: areas.length,
          itemBuilder: (ctx, i) {
            final area = areas[i];
            final key = 'area_${area.id}';
            final isSelected = _selectedFeatures.containsKey(key);
            final gisFeat = PolygonGisFeature.fromPolygon(area);
            final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(area.createdAt);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isSelected ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                  width: isSelected ? 1.5 : 1.0,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x04000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
                        activeColor: DataHubScreen._primaryEmerald,
                        checkColor: Colors.white,
                        side: BorderSide(
                          color: isSelected ? DataHubScreen._primaryEmerald : const Color(0xFF94A3B8),
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                        onChanged: (_) => _toggleSelection(key, gisFeat),
                      )
                    : Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: area.fillColor.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: area.strokeColor, width: 2),
                        ),
                        child: Icon(Icons.crop_square, color: area.strokeColor, size: 18),
                      ),
                title: Text(
                  area.name,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: DataHubScreen._textPrimary),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 3),
                    Text(
                      '${area.formattedArea} • Keliling: ${area.formattedPerimeter}',
                      style: const TextStyle(fontSize: 11, color: DataHubScreen._darkEmerald, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text('${area.category} • $dateStr', style: const TextStyle(fontSize: 10.5, color: DataHubScreen._textSecondary)),
                  ],
                ),
                trailing: _isSelectionMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_location_alt_outlined, color: DataHubScreen._primaryEmerald, size: 20),
                            tooltip: 'Edit Geometri',
                            onPressed: () {
                              ref.read(geometryEditorProvider.notifier).startEditingPolygon(area);
                              ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map tab
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: DataHubScreen._dangerRed, size: 20),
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
      loading: () => const Center(child: CircularProgressIndicator(color: DataHubScreen._primaryEmerald)),
      error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: DataHubScreen._dangerRed))),
    );
  }

  Future<void> _confirmDeleteArea(PolygonFeature area) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Hapus Area Poligon?', style: TextStyle(color: DataHubScreen._textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text('Apakah Anda yakin ingin menghapus area "${area.name}"?', style: const TextStyle(color: DataHubScreen._textSecondary, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('BATAL', style: TextStyle(color: DataHubScreen._textSecondary, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: DataHubScreen._dangerRed,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('HAPUS', style: TextStyle(fontWeight: FontWeight.bold)),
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
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Hapus Fitur Terpilih?', style: TextStyle(color: DataHubScreen._textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
        content: Text(
          'Apakah Anda yakin ingin menghapus $count fitur survei terpilih dari proyek aktif? Tindakan ini tidak dapat dibatalkan.',
          style: const TextStyle(color: DataHubScreen._textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('BATAL', style: TextStyle(color: DataHubScreen._textSecondary, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: DataHubScreen._dangerRed,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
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
            backgroundColor: DataHubScreen._darkEmerald,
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${layers.length} Layer Terpasang',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: DataHubScreen._textPrimary),
                  ),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Impor Layer', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DataHubScreen._primaryEmerald,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
                          Icon(Icons.layers_clear_outlined, size: 48, color: Color(0xFF94A3B8)),
                          SizedBox(height: 12),
                          Text(
                            'Belum ada layer yang diimpor',
                            style: TextStyle(color: DataHubScreen._textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Mendukung KML, KMZ, GeoJSON, GeoPDF, dan Shapefile ZIP.',
                            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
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
                            color: DataHubScreen._surfaceCard,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isMissing
                                  ? DataHubScreen._dangerRed.withValues(alpha: 0.5)
                                  : (l.isVisible
                                      ? (isGeoPdf ? const Color(0xFFD97706) : (l.color ?? DataHubScreen._primaryEmerald))
                                      : DataHubScreen._borderSlate),
                              width: 1,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x04000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: (l.color ?? DataHubScreen._primaryEmerald).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                isGeoPdf ? Icons.picture_as_pdf : Icons.polyline,
                                color: l.color ?? (isGeoPdf ? const Color(0xFFD97706) : DataHubScreen._primaryEmerald),
                                size: 18,
                              ),
                            ),
                            title: Text(
                              l.name,
                              style: const TextStyle(color: DataHubScreen._textPrimary, fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                            subtitle: Text(
                              '${l.fileType.toUpperCase()} • $countStr • z:${l.zIndex}',
                              style: const TextStyle(color: DataHubScreen._textSecondary, fontSize: 11),
                            ),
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
                                  activeThumbColor: isGeoPdf ? const Color(0xFFD97706) : (l.color ?? DataHubScreen._primaryEmerald),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 20, color: DataHubScreen._dangerRed),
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
      loading: () => const Center(child: CircularProgressIndicator(color: DataHubScreen._primaryEmerald)),
      error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: DataHubScreen._dangerRed))),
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
                backgroundColor: DataHubScreen._darkEmerald,
                content: Text('Berhasil memuat Offline Basemap: "${state.activeMbtilesName}" (${state.formattedFileSize})'),
              ),
            );
          } else {
            final err = ref.read(basemapProvider).errorMessage ?? 'Format file MBTiles tidak valid atau korup';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: DataHubScreen._dangerRed,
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
              backgroundColor: DataHubScreen._darkEmerald,
              content: Text('Berhasil mengimpor "${layer.name}" (${layer.totalFeatureCount} fitur)!'),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: DataHubScreen._dangerRed,
              content: Text('Gagal import: $e'),
            ),
          );
        }
      }
    }
  }
}
