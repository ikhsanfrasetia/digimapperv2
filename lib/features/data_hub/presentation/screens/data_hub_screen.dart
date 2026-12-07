import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import '../../../map/presentation/services/project_file_import.dart';

// Markers / Points
import '../../../markers/domain/models/field_marking.dart';
import '../../../markers/domain/models/marker_category.dart';
import '../../../markers/domain/models/waypoint.dart';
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

// Tracking
import '../../../tracking/domain/models/track.dart';
import '../../../tracking/presentation/screens/track_list_screen.dart';


// Layers
import '../../../map/domain/models/map_layer_state.dart';
import '../../../map/domain/providers/imported_layers_provider.dart';
import '../../../map/domain/providers/layer_manager_provider.dart';
import '../../../tracking/domain/providers/tracking_providers.dart';
import '../../../tracking/domain/services/imported_track_builder.dart';
import '../../../map/domain/models/imported_map_layer.dart';

// Central Sync & Packages
import '../../../sync/domain/providers/sync_providers.dart';
import '../../../sync/presentation/screens/sync_conflicts_screen.dart';
import '../../../sync/presentation/screens/mobile_packages_screen.dart';
import '../../../sync/presentation/widgets/sync_status_badge.dart';

/// Search text + creation-date range of one Data tab (Garis, Area, Track,
/// Layer Impor).
class _TabFilter {
  final TextEditingController controller = TextEditingController();
  DateTimeRange? range;

  String get query => controller.text.trim().toLowerCase();
  bool get isActive => query.isNotEmpty || range != null;

  bool matches(List<String?> texts, DateTime date) {
    if (query.isNotEmpty &&
        !texts.any((t) => t != null && t.toLowerCase().contains(query))) {
      return false;
    }
    final r = range;
    if (r != null) {
      final from = DateTime(r.start.year, r.start.month, r.start.day);
      final before = DateTime(r.end.year, r.end.month, r.end.day).add(const Duration(days: 1));
      if (date.isBefore(from) || !date.isBefore(before)) return false;
    }
    return true;
  }

  void dispose() => controller.dispose();
}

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

  // Search + date filters of the other tabs. The export button exports what
  // these filters (and the Titik filters) currently show.
  final _lineFilter = _TabFilter();
  final _areaFilter = _TabFilter();
  final _trackFilter = _TabFilter();
  final _layerFilter = _TabFilter();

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
    _lineFilter.dispose();
    _areaFilter.dispose();
    _trackFilter.dispose();
    _layerFilter.dispose();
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
        ref.read(layerManagerProvider.notifier).clearAllSelections();
      }
    });

    // Keep pending sync badge fresh when survey datasets update
    void scheduleSyncRefresh() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(syncSummaryProvider.notifier).refreshCounts();
        }
      });
    }

    ref.listen(tracksProvider, (_, _) => scheduleSyncRefresh());
    ref.listen(waypointsProvider, (_, _) => scheduleSyncRefresh());
    ref.listen(fieldMarkingsProvider, (_, _) => scheduleSyncRefresh());
    ref.listen(linesProvider, (_, _) => scheduleSyncRefresh());
    ref.listen(areasProvider, (_, _) => scheduleSyncRefresh());

    final activeProject = ref.watch(activeProjectProvider);
    final layerState = ref.watch(layerManagerProvider);
    final importedLayersCount = (ref.watch(importedLayersProvider).valueOrNull ?? const <ImportedMapLayer>[])
        .where((l) => l.isVisible && !l.hasMissingFile)
        .length;
    final totalCheckedLayers = layerState.selectiveItemCount +
        (layerState.showImportedVectors ? importedLayersCount : 0);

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
                  onPressed: _exportVisibleData,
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
      body: Column(
        children: [
          _buildSyncStatusBar(),
          Expanded(
            child: Stack(
              children: [
                TabBarView(
                  controller: _tabController,
                  children: [
                    _buildPointsTab(),
                    _buildLinesTab(),
                    _buildAreasTab(),
                    _buildTracksTab(),
                    _buildLayersTab(),
                  ],
                ),
                if (!_isSelectionMode && totalCheckedLayers > 0)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 12,
                    child: _buildFloatingMapActionBar(totalCheckedLayers),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _triggerManualSync() async {
    final result = await ref.read(syncSummaryProvider.notifier).syncNow();
    if (!mounted) return;
    final summary = ref.read(syncSummaryProvider);
    if (result == null) {
      if (summary.lastError != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(summary.lastError!),
            backgroundColor: DataHubScreen._dangerRed,
          ),
        );
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Sync selesai: ${result.pushedCount} terkirim, '
          '${result.pulledCount} diterima'
          '${result.uploadedPhotosCount > 0 ? ', ${result.uploadedPhotosCount} foto diunggah' : ''}'
          '${result.conflictCount > 0 ? ' (${result.conflictCount} konflik)' : ''}.',
        ),
        backgroundColor: result.conflictCount > 0
            ? const Color(0xFFD97706)
            : DataHubScreen._primaryEmerald,
      ),
    );
  }

  Widget _buildSyncStatusBar() {
    final summary = ref.watch(syncSummaryProvider);
    final hasPending = summary.pendingCount > 0;
    final hasConflict = summary.conflictCount > 0;

    final statusSection = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          summary.isSyncing
              ? Icons.sync
              : (hasConflict
                    ? Icons.warning_amber_rounded
                    : (hasPending
                          ? Icons.cloud_upload_outlined
                          : Icons.cloud_done_outlined)),
          size: 16,
          color: hasConflict
              ? const Color(0xFFD97706)
              : (hasPending
                    ? const Color(0xFF0369A1)
                    : DataHubScreen._primaryEmerald),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                summary.isSyncing
                    ? 'Menyinkronkan data...'
                    : (hasPending
                          ? '${summary.pendingCount} data menunggu sinkronisasi'
                          : 'Data lokal tersinkron'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: DataHubScreen._textPrimary,
                ),
              ),
              if (summary.lastError != null && !summary.isSyncing)
                Text(
                  summary.lastError!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: DataHubScreen._dangerRed,
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final actionButtons = <Widget>[
      if (hasConflict)
        InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const SyncConflictsScreen(),
            ),
          ),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Text(
              '${summary.conflictCount} Konflik',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFFB45309),
              ),
            ),
          ),
        ),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const MobilePackagesScreen(),
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: DataHubScreen._textPrimary,
          side: const BorderSide(color: DataHubScreen._borderSlate),
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.layers_outlined, size: 14),
        label: const Text(
          'Paket Peta',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
      ElevatedButton.icon(
        onPressed: summary.isSyncing ? null : _triggerManualSync,
        style: ElevatedButton.styleFrom(
          backgroundColor: DataHubScreen._primaryEmerald,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: summary.isSyncing
            ? const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.sync, size: 14),
        label: Text(
          summary.isSyncing ? 'Proses' : 'Sync Sekarang',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: DataHubScreen._borderSlate, width: 1),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SizedBox(
            width: constraints.maxWidth,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                  child: statusSection,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actionButtons,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==========================================
  // SUB-TAB 1: TITIK (Field Marks & Waypoints)
  // ==========================================
  bool get _pointsFiltered =>
      _pointFilterIndex != 0 ||
      ref.read(markerFilterCategoryProvider) != null ||
      ref.read(markerSearchQueryProvider).trim().isNotEmpty;

  /// Exports what the tabs currently show. Without any active filter this is
  /// the normal whole-project export (with its own date options).
  Future<void> _exportVisibleData() async {
    final anyFilter = _pointsFiltered || _lineFilter.isActive || _areaFilter.isActive || _trackFilter.isActive;
    if (!anyFilter) {
      ExportGisDialog.show(context);
      return;
    }

    final features = <GisFeature>[];

    // Titik: same rules as filteredWaypointsProvider / filteredFieldMarkingsProvider.
    final category = ref.read(markerFilterCategoryProvider)?.toLowerCase();
    final query = ref.read(markerSearchQueryProvider).toLowerCase().trim();
    bool pointMatches(String name, String? note, String cat) {
      final matchesCategory = category == null || cat.toLowerCase() == category;
      final matchesQuery = query.isEmpty ||
          name.toLowerCase().contains(query) ||
          (note?.toLowerCase().contains(query) ?? false) ||
          cat.toLowerCase().contains(query);
      return matchesCategory && matchesQuery;
    }

    if (_pointFilterIndex == 0 || _pointFilterIndex == 1) {
      final marks = await ref.read(fieldMarkingsProvider.future);
      features.addAll(marks
          .where((m) => pointMatches(m.title, m.note, m.category))
          .map(PointGisFeature.fromFieldMarking));
    }
    if (_pointFilterIndex == 0 || _pointFilterIndex == 2) {
      final wps = await ref.read(waypointsProvider.future);
      features.addAll(wps
          .where((w) => pointMatches(w.name, w.description, w.category))
          .map((w) => PointGisFeature.fromWaypoint(w)));
    }

    final lines = ref.read(linesProvider).valueOrNull ?? const <LineFeature>[];
    features.addAll(lines
        .where((l) => _lineFilter.matches([l.name, l.category], l.createdAt))
        .map(LineGisFeature.fromLine));

    final areas = ref.read(areasProvider).valueOrNull ?? const <PolygonFeature>[];
    features.addAll(areas
        .where((a) => _areaFilter.matches([a.name, a.category], a.createdAt))
        .map(PolygonGisFeature.fromPolygon));

    final allTracks = await ref.read(tracksProvider.future);
    final tracks = allTracks.where((t) => _trackFilter.matches([t.name], t.startTime)).toList();

    if (!mounted) return;
    if (features.isEmpty && tracks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak ada data yang cocok dengan filter untuk diekspor.')),
      );
      return;
    }

    ExportGisDialog.show(
      context,
      selectedFeatures: features,
      selectedTracks: tracks,
      title: 'EKSPOR DATA SESUAI FILTER',
    );
  }

  Future<void> _pickFilterRange(_TabFilter filter) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: filter.range,
      helpText: 'Filter tanggal dibuat',
      saveText: 'PILIH',
      builder: (ctx, child) => Theme(
        data: ThemeData.light().copyWith(
          colorScheme: const ColorScheme.light(
            primary: DataHubScreen._primaryEmerald,
            onPrimary: Colors.white,
            onSurface: DataHubScreen._textPrimary,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => filter.range = picked);
  }

  /// Search field + date filter button shared by Garis, Area, Track and Layer Impor.
  Widget _buildSearchFilterBar(
    _TabFilter filter,
    String hint, {
    Widget? quickActions,
  }) {
    final range = filter.range;
    final fmt = DateFormat('dd MMM yyyy');
    final rangeLabel = range == null
        ? 'Tanggal'
        : (DateUtils.isSameDay(range.start, range.end)
            ? fmt.format(range.start)
            : '${fmt.format(range.start)} – ${fmt.format(range.end)}');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Container(
            decoration: BoxDecoration(
              color: DataHubScreen._surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: DataHubScreen._borderSlate),
            ),
            child: TextField(
              controller: filter.controller,
              style: const TextStyle(color: DataHubScreen._textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                prefixIcon: const Icon(Icons.search, size: 19, color: DataHubScreen._textSecondary),
                suffixIcon: filter.controller.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18, color: DataHubScreen._textSecondary),
                        onPressed: () => setState(() => filter.controller.clear()),
                      )
                    : null,
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: InputBorder.none,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    InkWell(
                      onTap: () => _pickFilterRange(filter),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
                        decoration: BoxDecoration(
                          color: range != null ? DataHubScreen._softEmerald : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: range != null ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.event_note,
                              size: 15,
                              color: range != null ? DataHubScreen._primaryEmerald : DataHubScreen._textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              rangeLabel,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: range != null ? FontWeight.bold : FontWeight.w600,
                                color: range != null ? DataHubScreen._darkEmerald : DataHubScreen._textSupporting,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (range != null)
                      IconButton(
                        icon: const Icon(Icons.close, size: 16, color: DataHubScreen._textSecondary),
                        tooltip: 'Hapus filter tanggal',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => filter.range = null),
                      ),
                    ?quickActions,
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuickSelectButtons({
    required VoidCallback? onSelectAll,
    required VoidCallback? onClear,
    bool hasAnyChecked = false,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onSelectAll,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: DataHubScreen._borderSlate),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.done_all, size: 14, color: DataHubScreen._primaryEmerald),
                SizedBox(width: 4),
                Text(
                  'Pilih Semua',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: DataHubScreen._textSupporting,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        InkWell(
          onTap: hasAnyChecked ? onClear : null,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
            decoration: BoxDecoration(
              color: hasAnyChecked ? const Color(0xFFFEF2F2) : Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: hasAnyChecked ? const Color(0xFFFCA5A5) : DataHubScreen._borderSlate,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.layers_clear_outlined,
                  size: 14,
                  color: hasAnyChecked ? DataHubScreen._dangerRed : const Color(0xFF94A3B8),
                ),
                const SizedBox(width: 4),
                Text(
                  'Kosongkan',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: hasAnyChecked ? DataHubScreen._dangerRed : const Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFloatingMapActionBar(int totalCheckedLayers) {
    return Material(
      elevation: 6,
      shadowColor: const Color(0x330F172A),
      borderRadius: BorderRadius.circular(14),
      color: DataHubScreen._textPrimary,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _showCheckedLayersOnMap,
                style: ElevatedButton.styleFrom(
                  backgroundColor: DataHubScreen._primaryEmerald,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.layers, size: 18),
                label: Text(
                  'Tampilkan di Peta ($totalCheckedLayers Layer)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Reset Centang',
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () async {
                  ref.read(layerManagerProvider.notifier).clearAllSelections();
                  await ref.read(importedLayersProvider.notifier).setAllLayersVisibility(false);
                  ref.read(selectedTrackProvider.notifier).state = null;
                },
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF334155)),
                  ),
                  child: const Icon(Icons.close, size: 18, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _focusSingleItemOnMap({
    required LayerItemType type,
    required int? id,
    required LatLngBounds? bounds,
    double maxZoom = 18.0,
  }) async {
    if (id != null) {
      ref.read(layerManagerProvider.notifier).focusExclusiveItem(type, id);
      await ref.read(importedLayersProvider.notifier).setAllLayersVisibility(false);
    }
    ref.read(selectedTrackProvider.notifier).state = null;
    if (bounds != null) {
      triggerMapFocusBounds(ref, bounds, maxZoom: maxZoom);
    }
    ref.read(navigationTabIndexProvider.notifier).state = 0;
  }

  Future<void> _showCheckedLayersOnMap() async {
    final layerState = ref.read(layerManagerProvider);
    ref.read(selectedTrackProvider.notifier).state = null;

    final allPoints = <LatLng>[];

    final marks = ref.read(fieldMarkingsProvider).valueOrNull ?? const <FieldMarking>[];
    for (final m in marks) {
      if (m.id != null && layerState.visibleFieldMarkingIds.contains(m.id) && m.isValidCoordinate) {
        allPoints.add(LatLng(m.latitude, m.longitude));
      }
    }

    final waypoints = ref.read(waypointsProvider).valueOrNull ?? const <Waypoint>[];
    for (final w in waypoints) {
      if (w.id != null && layerState.visibleWaypointIds.contains(w.id) && w.isValidCoordinate) {
        allPoints.add(LatLng(w.latitude, w.longitude));
      }
    }

    final lines = ref.read(linesProvider).valueOrNull ?? const <LineFeature>[];
    for (final l in lines) {
      if (l.id != null && layerState.visibleLineIds.contains(l.id)) {
        allPoints.addAll(l.points);
      }
    }

    final areas = ref.read(areasProvider).valueOrNull ?? const <PolygonFeature>[];
    for (final a in areas) {
      if (a.id != null && layerState.visibleAreaIds.contains(a.id)) {
        allPoints.addAll(a.points);
      }
    }

    for (final trackId in layerState.visibleTrackIds) {
      final geom = await ref.read(trackGeometryProvider(trackId).future);
      if (geom != null) {
        for (final p in geom.points) {
          if (p.isValidCoordinate) {
            allPoints.add(LatLng(p.latitude, p.longitude));
          }
        }
      }
    }

    final imported = ref.read(importedLayersProvider).valueOrNull ?? const <ImportedMapLayer>[];
    final hasVisibleImported = imported.any((l) => l.isVisible && !l.hasMissingFile);
    if (hasVisibleImported) {
      ref.read(layerManagerProvider.notifier).enableImportedOverlays();
      for (final l in imported) {
        if (!l.isVisible || l.hasMissingFile) continue;
        if (l.bounds != null) {
          allPoints.add(l.bounds!.southWest);
          allPoints.add(l.bounds!.northEast);
        } else {
          for (final m in l.features.markers) {
            allPoints.add(m.point);
          }
          for (final pl in l.features.polylines) {
            allPoints.addAll(pl.points);
          }
          for (final pg in l.features.polygons) {
            allPoints.addAll(pg.points);
          }
        }
      }
    }

    if (!mounted) return;
    if (allPoints.isNotEmpty) {
      final bounds = LatLngBounds.fromPoints(allPoints);
      triggerMapFocusBounds(
        ref,
        bounds,
        maxZoom: allPoints.length == 1 ? 17.5 : 18.0,
      );
    }
    ref.read(navigationTabIndexProvider.notifier).state = 0;
  }

  /// "Lihat Detail" on an imported layer: switch to the map focused on it.
  Future<void> _openLayerDetail(ImportedMapLayer l) async {
    final notifier = ref.read(importedLayersProvider.notifier);
    if (!l.isVisible && l.id != null) await notifier.toggleVisibility(l.id!);
    ref.read(layerManagerProvider.notifier).enableImportedOverlays();
    if (!mounted) return;

    if (l.fileType.toLowerCase() == 'gpx' && ImportedTrackBuilder.canOpen(l)) {
      final track = await ImportedTrackBuilder.fromLayer(l);
      if (!mounted) return;
      if (track != null) {
        // The map fits the track and opens its detail sheet.
        ref.read(selectedTrackProvider.notifier).state = track;
        ref.read(navigationTabIndexProvider.notifier).state = 0;
        return;
      }
    }

    if (l.bounds == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lokasi layer ini belum diketahui.')),
      );
      return;
    }
    ref.read(selectedImportedLayerProvider.notifier).state = l;
    ref.read(navigationTabIndexProvider.notifier).state = 0;
  }

  Widget _buildNoMatch(String what) {
    return Center(
      child: Text(
        'Tidak ada $what yang cocok dengan filter',
        style: const TextStyle(color: DataHubScreen._textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
      ),
    );
  }

  Widget _buildPointsTab() {
    final selectedCategory = ref.watch(markerFilterCategoryProvider);
    final markingsAsync = ref.watch(filteredFieldMarkingsProvider);
    final waypointsAsync = ref.watch(filteredWaypointsProvider);
    final layerState = ref.watch(layerManagerProvider);

    final int activeFilterCount =
        (_pointFilterIndex != 0 ? 1 : 0) +
        (selectedCategory != null ? 1 : 0);

    final marks = markingsAsync.valueOrNull ?? const <FieldMarking>[];
    final wps = waypointsAsync.valueOrNull ?? const <Waypoint>[];
    final showMarks = _pointFilterIndex == 0 || _pointFilterIndex == 1;
    final showWps = _pointFilterIndex == 0 || _pointFilterIndex == 2;
    final hasAnyPointChecked = (showMarks && layerState.visibleFieldMarkingIds.isNotEmpty) ||
        (showWps && layerState.visibleWaypointIds.isNotEmpty);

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

        // 2. Filter Button + Quick Checklist Actions
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InkWell(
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
                if ((showMarks && marks.isNotEmpty) || (showWps && wps.isNotEmpty))
                  _buildQuickSelectButtons(
                    hasAnyChecked: hasAnyPointChecked,
                    onSelectAll: () {
                      final notifier = ref.read(layerManagerProvider.notifier);
                      if (showMarks) {
                        notifier.selectAllInCategory(
                          LayerItemType.fieldMarking,
                          marks.map((m) => m.id).whereType<int>(),
                        );
                      }
                      if (showWps) {
                        notifier.selectAllInCategory(
                          LayerItemType.waypoint,
                          wps.map((w) => w.id).whereType<int>(),
                        );
                      }
                    },
                    onClear: () {
                      final notifier = ref.read(layerManagerProvider.notifier);
                      if (showMarks) notifier.clearCategory(LayerItemType.fieldMarking);
                      if (showWps) notifier.clearCategory(LayerItemType.waypoint);
                    },
                  ),
              ],
            ),
          ),
        ),

        // 3. Content List
        Expanded(
          child: Builder(
            builder: (context) {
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                children: [
                  if (showMarks)
                    ...marks.map((m) {
                      final key = 'field_marking_${m.id}';
                      final isSelected = _selectedFeatures.containsKey(key);
                      final isLayerChecked = layerState.isItemChecked(LayerItemType.fieldMarking, m.id);
                      final isHighlighted = _isSelectionMode ? isSelected : isLayerChecked;
                      final cat = m.markerCategory;
                      final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(m.createdAt);
                      final gisFeat = PointGisFeature.fromFieldMarking(m);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isHighlighted ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isHighlighted ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                            width: isHighlighted ? 1.5 : 1.0,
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
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: Checkbox(
                                        value: isLayerChecked,
                                        activeColor: DataHubScreen._primaryEmerald,
                                        checkColor: Colors.white,
                                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        onChanged: m.id == null
                                            ? null
                                            : (_) => ref
                                                .read(layerManagerProvider.notifier)
                                                .toggleItem(LayerItemType.fieldMarking, m.id!),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: cat.color.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: cat.color.withValues(alpha: 0.25)),
                                      ),
                                      child: Icon(cat.icon, color: cat.color, size: 17),
                                    ),
                                  ],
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
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${m.latitude.toStringAsFixed(6)}, ${m.longitude.toStringAsFixed(6)} · GPS',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: DataHubScreen._darkEmerald,
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SyncStatusBadge(
                                    syncStatus: m.syncStatus,
                                    syncedAt: m.syncedAt,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          trailing: _isSelectionMode
                              ? null
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.map_outlined, color: DataHubScreen._primaryEmerald, size: 19),
                                      tooltip: 'Lihat di Peta',
                                      padding: const EdgeInsets.all(4),
                                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                      onPressed: () => _focusSingleItemOnMap(
                                        type: LayerItemType.fieldMarking,
                                        id: m.id,
                                        bounds: m.isValidCoordinate
                                            ? LatLngBounds(LatLng(m.latitude, m.longitude), LatLng(m.latitude, m.longitude))
                                            : null,
                                        maxZoom: 17.5,
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right, color: Color(0xFF94A3B8), size: 18),
                                  ],
                                ),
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
                      final isLayerChecked = layerState.isItemChecked(LayerItemType.waypoint, w.id);
                      final isHighlighted = _isSelectionMode ? isSelected : isLayerChecked;
                      final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(w.createdAt);
                      final gisFeat = PointGisFeature.fromWaypoint(w);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isHighlighted ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isHighlighted ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                            width: isHighlighted ? 1.5 : 1.0,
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
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: Checkbox(
                                        value: isLayerChecked,
                                        activeColor: DataHubScreen._primaryEmerald,
                                        checkColor: Colors.white,
                                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        onChanged: w.id == null
                                            ? null
                                            : (_) => ref
                                                .read(layerManagerProvider.notifier)
                                                .toggleItem(LayerItemType.waypoint, w.id!),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.25)),
                                      ),
                                      child: const Icon(Icons.flag, color: Color(0xFF16A34A), size: 17),
                                    ),
                                  ],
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
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${w.latitude.toStringAsFixed(6)}, ${w.longitude.toStringAsFixed(6)} · Manual',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF16A34A),
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SyncStatusBadge(
                                    syncStatus: w.syncStatus,
                                    syncedAt: w.syncedAt,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          trailing: _isSelectionMode
                              ? null
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.map_outlined, color: DataHubScreen._primaryEmerald, size: 19),
                                      tooltip: 'Lihat di Peta',
                                      padding: const EdgeInsets.all(4),
                                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                      onPressed: () => _focusSingleItemOnMap(
                                        type: LayerItemType.waypoint,
                                        id: w.id,
                                        bounds: w.isValidCoordinate
                                            ? LatLngBounds(LatLng(w.latitude, w.longitude), LatLng(w.latitude, w.longitude))
                                            : null,
                                        maxZoom: 17.5,
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right, color: Color(0xFF94A3B8), size: 18),
                                  ],
                                ),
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
    final layerState = ref.watch(layerManagerProvider);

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

        final shown = lines.where((l) => _lineFilter.matches([l.name, l.category], l.createdAt)).toList();
        return Column(
          children: [
            _buildSearchFilterBar(
              _lineFilter,
              'Cari nama garis, kategori...',
              quickActions: shown.isEmpty
                  ? null
                  : _buildQuickSelectButtons(
                      hasAnyChecked: layerState.visibleLineIds.isNotEmpty,
                      onSelectAll: () => ref.read(layerManagerProvider.notifier).selectAllInCategory(
                            LayerItemType.line,
                            shown.map((l) => l.id).whereType<int>(),
                          ),
                      onClear: () => ref.read(layerManagerProvider.notifier).clearCategory(LayerItemType.line),
                    ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? _buildNoMatch('garis')
                  : ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
          itemCount: shown.length,
          itemBuilder: (ctx, i) {
            final line = shown[i];
            final key = 'line_${line.id}';
            final isSelected = _selectedFeatures.containsKey(key);
            final isLayerChecked = layerState.isItemChecked(LayerItemType.line, line.id);
            final isHighlighted = _isSelectionMode ? isSelected : isLayerChecked;
            final gisFeat = LineGisFeature.fromLine(line);
            final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(line.createdAt);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isHighlighted ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isHighlighted ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                  width: isHighlighted ? 1.5 : 1.0,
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
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: isLayerChecked,
                              activeColor: DataHubScreen._primaryEmerald,
                              checkColor: Colors.white,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              onChanged: line.id == null
                                  ? null
                                  : (_) => ref
                                      .read(layerManagerProvider.notifier)
                                      .toggleItem(LayerItemType.line, line.id!),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: line.color.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                              border: Border.all(color: line.color, width: 2),
                            ),
                            child: Icon(Icons.timeline, color: line.color, size: 17),
                          ),
                        ],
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
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          dateStr,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: DataHubScreen._textSecondary,
                          ),
                        ),
                        SyncStatusBadge(
                          syncStatus: line.syncStatus,
                          syncedAt: line.syncedAt,
                        ),
                      ],
                    ),
                  ],
                ),
                trailing: _isSelectionMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.map_outlined, color: DataHubScreen._primaryEmerald, size: 19),
                            tooltip: 'Lihat di Peta',
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            onPressed: () => _focusSingleItemOnMap(
                              type: LayerItemType.line,
                              id: line.id,
                              bounds: line.points.isNotEmpty ? LatLngBounds.fromPoints(line.points) : null,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_location_alt_outlined, color: DataHubScreen._primaryEmerald, size: 19),
                            tooltip: 'Edit Geometri',
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            onPressed: () {
                              ref.read(geometryEditorProvider.notifier).startEditingLine(line);
                              ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map tab
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: DataHubScreen._dangerRed, size: 19),
                            tooltip: 'Hapus Garis',
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            onPressed: () => _confirmDeleteLine(line),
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
      if (ref.read(layerManagerProvider).isItemChecked(LayerItemType.line, line.id)) {
        ref.read(layerManagerProvider.notifier).toggleItem(LayerItemType.line, line.id!);
      }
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
    final layerState = ref.watch(layerManagerProvider);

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

        final shown = areas.where((a) => _areaFilter.matches([a.name, a.category], a.createdAt)).toList();
        return Column(
          children: [
            _buildSearchFilterBar(
              _areaFilter,
              'Cari nama area, kategori...',
              quickActions: shown.isEmpty
                  ? null
                  : _buildQuickSelectButtons(
                      hasAnyChecked: layerState.visibleAreaIds.isNotEmpty,
                      onSelectAll: () => ref.read(layerManagerProvider.notifier).selectAllInCategory(
                            LayerItemType.area,
                            shown.map((a) => a.id).whereType<int>(),
                          ),
                      onClear: () => ref.read(layerManagerProvider.notifier).clearCategory(LayerItemType.area),
                    ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? _buildNoMatch('area')
                  : ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
          itemCount: shown.length,
          itemBuilder: (ctx, i) {
            final area = shown[i];
            final key = 'area_${area.id}';
            final isSelected = _selectedFeatures.containsKey(key);
            final isLayerChecked = layerState.isItemChecked(LayerItemType.area, area.id);
            final isHighlighted = _isSelectionMode ? isSelected : isLayerChecked;
            final gisFeat = PolygonGisFeature.fromPolygon(area);
            final dateStr = DateFormat('dd MMM yyyy • HH:mm').format(area.createdAt);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: isHighlighted ? DataHubScreen._softEmerald : DataHubScreen._surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isHighlighted ? DataHubScreen._primaryEmerald : DataHubScreen._borderSlate,
                  width: isHighlighted ? 1.5 : 1.0,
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
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: isLayerChecked,
                              activeColor: DataHubScreen._primaryEmerald,
                              checkColor: Colors.white,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              onChanged: area.id == null
                                  ? null
                                  : (_) => ref
                                      .read(layerManagerProvider.notifier)
                                      .toggleItem(LayerItemType.area, area.id!),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: area.fillColor.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: area.strokeColor, width: 2),
                            ),
                            child: Icon(Icons.crop_square, color: area.strokeColor, size: 17),
                          ),
                        ],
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
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${area.category} • $dateStr',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: DataHubScreen._textSecondary,
                          ),
                        ),
                        SyncStatusBadge(
                          syncStatus: area.syncStatus,
                          syncedAt: area.syncedAt,
                        ),
                      ],
                    ),
                  ],
                ),
                trailing: _isSelectionMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.map_outlined, color: DataHubScreen._primaryEmerald, size: 19),
                            tooltip: 'Lihat di Peta',
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            onPressed: () => _focusSingleItemOnMap(
                              type: LayerItemType.area,
                              id: area.id,
                              bounds: area.points.isNotEmpty ? LatLngBounds.fromPoints(area.points) : null,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_location_alt_outlined, color: DataHubScreen._primaryEmerald, size: 19),
                            tooltip: 'Edit Geometri',
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            onPressed: () {
                              ref.read(geometryEditorProvider.notifier).startEditingPolygon(area);
                              ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map tab
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: DataHubScreen._dangerRed, size: 19),
                            tooltip: 'Hapus Poligon',
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            onPressed: () => _confirmDeleteArea(area),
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
      if (ref.read(layerManagerProvider).isItemChecked(LayerItemType.area, area.id)) {
        ref.read(layerManagerProvider.notifier).toggleItem(LayerItemType.area, area.id!);
      }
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

      // Remove deleted IDs from selective checklist if checked
      final layerNotifier = ref.read(layerManagerProvider.notifier);
      final currentLayers = ref.read(layerManagerProvider);
      for (final id in wpIds) {
        if (currentLayers.isItemChecked(LayerItemType.waypoint, id)) {
          layerNotifier.toggleItem(LayerItemType.waypoint, id);
        }
      }
      for (final id in fmIds) {
        if (currentLayers.isItemChecked(LayerItemType.fieldMarking, id)) {
          layerNotifier.toggleItem(LayerItemType.fieldMarking, id);
        }
      }
      for (final id in lineIds) {
        if (currentLayers.isItemChecked(LayerItemType.line, id)) {
          layerNotifier.toggleItem(LayerItemType.line, id);
        }
      }
      for (final id in areaIds) {
        if (currentLayers.isItemChecked(LayerItemType.area, id)) {
          layerNotifier.toggleItem(LayerItemType.area, id);
        }
      }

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
    final allTracks = ref.watch(tracksProvider).valueOrNull ?? const <Track>[];
    final layerState = ref.watch(layerManagerProvider);
    final shownTracks = _trackFilter.isActive
        ? allTracks.where((t) => _trackFilter.matches([t.name], t.startTime)).toList()
        : allTracks;

    return Column(
      children: [
        _buildSearchFilterBar(
          _trackFilter,
          'Cari nama track...',
          quickActions: shownTracks.isEmpty
              ? null
              : _buildQuickSelectButtons(
                  hasAnyChecked: layerState.visibleTrackIds.isNotEmpty,
                  onSelectAll: () => ref.read(layerManagerProvider.notifier).selectAllInCategory(
                        LayerItemType.track,
                        shownTracks.map((t) => t.id).whereType<int>(),
                      ),
                  onClear: () => ref.read(layerManagerProvider.notifier).clearCategory(LayerItemType.track),
                ),
        ),
        Expanded(
          child: TrackListScreen(
            filter: _trackFilter.isActive ? (t) => _trackFilter.matches([t.name], t.startTime) : null,
          ),
        ),
      ],
    );
  }

  // ==========================================
  // SUB-TAB 5: LAYER IMPOR
  // ==========================================
  Widget _buildLayersTab() {
    final importedLayersAsync = ref.watch(importedLayersProvider);

    return importedLayersAsync.when(
      data: (layers) {
        // Display filter only: imported layers are not part of the export.
        final shownLayers =
            layers.where((l) => _layerFilter.matches([l.name, l.fileType], l.createdAt)).toList();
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
            if (layers.isNotEmpty)
              _buildSearchFilterBar(
                _layerFilter,
                'Cari nama layer, jenis file...',
                quickActions: shownLayers.isEmpty
                    ? null
                    : _buildQuickSelectButtons(
                        hasAnyChecked: layers.any((l) => l.isVisible),
                        onSelectAll: () async {
                          ref.read(layerManagerProvider.notifier).enableImportedOverlays();
                          final notifier = ref.read(importedLayersProvider.notifier);
                          for (final l in shownLayers) {
                            if (!l.isVisible && l.id != null) {
                              await notifier.setLayerVisibility(l.id!, true);
                            }
                          }
                        },
                        onClear: () async {
                          final notifier = ref.read(importedLayersProvider.notifier);
                          for (final l in shownLayers) {
                            if (l.isVisible && l.id != null) {
                              await notifier.setLayerVisibility(l.id!, false);
                            }
                          }
                        },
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
                            'Mendukung KML, KMZ, GeoJSON, GPX, GeoPDF, dan Shapefile ZIP.',
                            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                          ),
                        ],
                      ),
                    )
                  : shownLayers.isEmpty
                      ? _buildNoMatch('layer')
                      : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                      itemCount: shownLayers.length,
                      itemBuilder: (ctx, i) {
                        final l = shownLayers[i];
                        final isMissing = l.hasMissingFile;
                        final isGeoPdf = l.isGeoPdf;
                        final countStr = '${l.polygonCount} poly • ${l.lineCount} lines • ${l.pointCount} pts';
                        final activeAccent = isGeoPdf
                            ? const Color(0xFFD97706)
                            : (l.color ?? DataHubScreen._primaryEmerald);

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: l.isVisible && !isMissing
                                ? DataHubScreen._softEmerald
                                : DataHubScreen._surfaceCard,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isMissing
                                  ? DataHubScreen._dangerRed.withValues(alpha: 0.5)
                                  : (l.isVisible ? activeAccent : DataHubScreen._borderSlate),
                              width: l.isVisible && !isMissing ? 1.5 : 1.0,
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
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            onTap: isMissing || l.id == null
                                ? null
                                : () async {
                                    final willShow = !l.isVisible;
                                    if (willShow) {
                                      ref.read(layerManagerProvider.notifier).enableImportedOverlays();
                                    }
                                    await ref.read(importedLayersProvider.notifier).toggleVisibility(l.id!);
                                  },
                            leading: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: Checkbox(
                                    value: l.isVisible && !isMissing,
                                    activeColor: activeAccent,
                                    checkColor: Colors.white,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    onChanged: isMissing || l.id == null
                                        ? null
                                        : (_) async {
                                            final willShow = !l.isVisible;
                                            if (willShow) {
                                              ref.read(layerManagerProvider.notifier).enableImportedOverlays();
                                            }
                                            await ref.read(importedLayersProvider.notifier).toggleVisibility(l.id!);
                                          },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.all(7),
                                  decoration: BoxDecoration(
                                    color: (l.color ?? DataHubScreen._primaryEmerald).withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    isGeoPdf ? Icons.picture_as_pdf : Icons.polyline,
                                    color: l.color ?? (isGeoPdf ? const Color(0xFFD97706) : DataHubScreen._primaryEmerald),
                                    size: 17,
                                  ),
                                ),
                              ],
                            ),
                            title: Text(
                              l.name,
                              style: const TextStyle(color: DataHubScreen._textPrimary, fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                            // GeoPDF: no subtitle (the CRS text was a long, unreadable WKT).
                            subtitle: isGeoPdf
                                ? null
                                : Text(
                                    '${l.fileType.toUpperCase()} • $countStr • z:${l.zIndex}',
                                    style: const TextStyle(color: DataHubScreen._textSecondary, fontSize: 11),
                                  ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // "Lihat Detail": go to the map focused on this layer.
                                // GPX opens like a recorded track (arrows,
                                // start/finish, statistics); other layers zoom in.
                                if (!isMissing)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 2),
                                    child: Material(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(8),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => _openLayerDetail(l),
                                        child: const Padding(
                                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.travel_explore, size: 18, color: Color(0xFF2563EB)),
                                              SizedBox(height: 2),
                                              Text('Detail',
                                                  style: TextStyle(
                                                      color: Color(0xFF2563EB), fontSize: 10, fontWeight: FontWeight.w600)),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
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
    await pickProjectFile(context, ref);
  }
}
