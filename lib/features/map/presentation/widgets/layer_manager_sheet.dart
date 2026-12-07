import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/project_file_import.dart';
import '../../../projects/domain/providers/project_providers.dart';
import 'package:flutter_map/flutter_map.dart';
import '../../domain/models/map_layer_state.dart';
import '../../domain/providers/layer_manager_provider.dart';
import '../../domain/models/imported_map_layer.dart';
import '../../domain/providers/imported_layers_provider.dart';
import '../../domain/models/tile_source_config.dart';
import '../../domain/models/basemap_state.dart';
import '../../domain/providers/basemap_provider.dart';
import '../../domain/models/offline_basemap_meta.dart';
import '../../../gis/domain/models/line_feature.dart';
import '../../../gis/domain/models/polygon_feature.dart';
import '../../../gis/domain/providers/gis_providers.dart';
import '../../../gis/domain/providers/polygon_marking_provider.dart';
import '../../../markers/domain/models/field_marking.dart';
import '../../../markers/domain/models/waypoint.dart';
import '../../../markers/domain/providers/markers_providers.dart';
import '../../../tracking/domain/models/track.dart';
import '../../../tracking/domain/providers/tracking_providers.dart';
import '../../../geopdf/domain/services/geo_pdf_service.dart';

class LayerManagerSheet extends ConsumerWidget {
  final void Function(ImportedMapLayer)? onZoomToLayer;
  final LatLngBounds? currentBounds;

  const LayerManagerSheet({
    super.key,
    this.onZoomToLayer,
    this.currentBounds,
  });

  static void show(
    BuildContext context, {
    void Function(ImportedMapLayer)? onZoomToLayer,
    LatLngBounds? currentBounds,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => LayerManagerSheet(
        onZoomToLayer: onZoomToLayer,
        currentBounds: currentBounds,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layerState = ref.watch(layerManagerProvider);
    final notifier = ref.read(layerManagerProvider.notifier);
    final basemap = ref.watch(basemapProvider);
    final basemapNotifier = ref.read(basemapProvider.notifier);
    final importedLayersAsync = ref.watch(importedLayersProvider);
    final areasAsync = ref.watch(areasProvider);
    final linesAsync = ref.watch(linesProvider);
    final waypointsAsync = ref.watch(waypointsProvider);
    final markingsAsync = ref.watch(fieldMarkingsProvider);
    final tracksAsync = ref.watch(tracksProvider);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Color(0x1E0F172A),
            blurRadius: 20,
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
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Color(0xFFECFDF5),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.layers_outlined, color: Color(0xFF10B981), size: 20),
                    ),
                    SizedBox(width: 10),
                    Text(
                      'LAYER MANAGER',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: Color(0xFF0F172A),
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
                TextButton(
                  onPressed: () => notifier.resetDefaults(),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF64748B),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  child: const Text(
                    'Reset',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const Divider(height: 18, color: Color(0xFFE2E8F0)),
            if (layerState.useSelectiveFilter)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.filter_alt_outlined, size: 16, color: Color(0xFF047857)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Filter selektif aktif (${layerState.selectiveItemCount} item terpilih)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF065F46),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => notifier.clearAllSelections(),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF047857),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Tampilkan Semua',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                children: [
                  // 1. BASEMAP
                  _buildSectionHeader(
                    'BASEMAP',
                    trailing: SizedBox(
                      height: 24,
                      child: Switch(
                        value: layerState.showBaseMap,
                        onChanged: (_) => notifier.toggleBaseMap(),
                        activeThumbColor: const Color(0xFF10B981),
                        activeTrackColor: const Color(0xFFA7F3D0),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ),
                  if (layerState.showBaseMap) ...[
                    // Responsive Basemap Card Grid Selector
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 4 Primary Basemap Option Cards (Adaptive Layout)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final isWide = constraints.maxWidth > 480;
                              return GridView.count(
                                crossAxisCount: isWide ? 4 : 2,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                childAspectRatio: isWide ? 1.6 : (constraints.maxWidth < 360 ? 1.7 : 1.95),
                                children: [
                                  // Card 1: OpenStreetMap Standard (Roadmap)
                                  _BasemapCard(
                                    title: 'OpenStreetMap',
                                    subtitle: 'Standar & Jalan',
                                    icon: Icons.map_outlined,
                                    isActive: basemap.isOnline && basemap.onlineSourceId == 'osm',
                                    activeColor: const Color(0xFF10B981),
                                    onTap: () {
                                      basemapNotifier.setSourceType(BasemapSourceType.onlineOsm);
                                      basemapNotifier.setOnlineSource('osm');
                                    },
                                  ),
                                  // Card 2: OpenTopoMap
                                  _BasemapCard(
                                    title: 'OpenTopoMap',
                                    subtitle: 'Kontur & Relief',
                                    icon: Icons.terrain_outlined,
                                    isActive: basemap.isOnline && basemap.onlineSourceId == 'opentopomap',
                                    activeColor: const Color(0xFF10B981),
                                    onTap: () {
                                      basemapNotifier.setSourceType(BasemapSourceType.onlineOsm);
                                      basemapNotifier.setOnlineSource('opentopomap');
                                    },
                                  ),
                                  // Card 3: MapTiler Satellite Hybrid
                                  _BasemapCard(
                                    title: 'Satelit Hybrid',
                                    subtitle: 'Citra & Label',
                                    icon: Icons.satellite_alt_outlined,
                                    isActive: basemap.isOnline && basemap.onlineSourceId == 'maptiler_satellite',
                                    activeColor: const Color(0xFF0284C7),
                                    onTap: () {
                                      basemapNotifier.setSourceType(BasemapSourceType.onlineOsm);
                                      basemapNotifier.setOnlineSource('maptiler_satellite');
                                    },
                                  ),
                                  // Card 4: Offline MBTiles
                                  _BasemapCard(
                                    title: 'Offline MBTiles',
                                    subtitle: basemap.hasActiveMbtiles
                                        ? (basemap.activeMbtilesName ?? 'Peta Aktif')
                                        : (basemap.projectOfflineMaps.isEmpty
                                            ? 'Belum ada file'
                                            : '${basemap.projectOfflineMaps.length} file lokal'),
                                    icon: Icons.sd_storage_outlined,
                                    isActive: basemap.isOffline,
                                    activeColor: const Color(0xFF0284C7),
                                    badgeText: basemap.hasActiveMbtiles ? 'AKTIF' : 'PILIH',
                                    onTap: () {
                                      basemapNotifier.setSourceType(BasemapSourceType.offlineMbtiles);
                                    },
                                  ),
                                ],
                              );
                            },
                          ),

                          const SizedBox(height: 8),

                          // Preset Tambahan Dropdown (MapTiler OSM, MapTiler Outdoor, Custom XYZ)
                          Theme(
                            data: Theme.of(context).copyWith(
                              dividerColor: Colors.transparent,
                            ),
                            child: ExpansionTile(
                              tilePadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                              childrenPadding: EdgeInsets.zero,
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              title: const Row(
                                children: [
                                  Icon(Icons.tune, size: 14, color: Color(0xFF64748B)),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Preset Provider Lainnya',
                                      style: TextStyle(
                                        color: Color(0xFF475569),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              children: [
                                Container(
                                  margin: const EdgeInsets.only(top: 4, bottom: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: DownloadableTileSource.defaultPresets.any((s) => s.id == basemap.onlineSourceId)
                                          ? basemap.onlineSourceId
                                          : 'osm',
                                      isExpanded: true,
                                      dropdownColor: Colors.white,
                                      style: const TextStyle(color: Color(0xFF0F172A), fontSize: 12),
                                      icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF64748B)),
                                      items: DownloadableTileSource.defaultPresets.map((source) {
                                        return DropdownMenuItem<String>(
                                          value: source.id,
                                          child: Row(
                                            children: [
                                              Icon(
                                                source.id == 'osm'
                                                    ? Icons.public
                                                    : (source.id.contains('satellite')
                                                        ? Icons.satellite_alt
                                                        : (source.id.contains('topo') || source.id.contains('outdoor')
                                                            ? Icons.terrain
                                                            : Icons.map)),
                                                size: 14,
                                                color: const Color(0xFF0284C7),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  source.name,
                                                  style: const TextStyle(
                                                    color: Color(0xFF0F172A),
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: (newId) {
                                        if (newId != null) {
                                          basemapNotifier.setSourceType(BasemapSourceType.onlineOsm);
                                          basemapNotifier.setOnlineSource(newId);
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // MapTiler API Key Configuration Banner (if MapTiler source active)
                          if (basemap.isOnline && basemap.onlineSourceId.startsWith('maptiler')) ...[
                            if (basemap.isOnlineConfigured) ...[
                              Container(
                                margin: const EdgeInsets.only(top: 4, bottom: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFCBD5E1)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.vpn_key, size: 13, color: Color(0xFF0284C7)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'MapTiler Key: ${basemap.maskedMaptilerApiKey}',
                                        style: const TextStyle(
                                          color: Color(0xFF334155),
                                          fontSize: 10.5,
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () => _showMaptilerApiKeyDialog(context, ref, basemap.maptilerApiKey),
                                      child: const Padding(
                                        padding: EdgeInsets.all(2),
                                        child: Icon(Icons.edit, size: 14, color: Color(0xFF0284C7)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Container(
                                margin: const EdgeInsets.only(top: 4, bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(Icons.warning_amber_rounded, size: 15, color: Color(0xFFD97706)),
                                        SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Provider memerlukan API key. Konfigurasi provider terlebih dahulu.',
                                            style: TextStyle(color: Color(0xFF92400E), fontSize: 11, fontWeight: FontWeight.w500),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        onPressed: () => _showMaptilerApiKeyDialog(context, ref, basemap.maptilerApiKey),
                                        icon: const Icon(Icons.vpn_key, size: 13, color: Color(0xFFB45309)),
                                        label: const Text('Konfigurasi API Key', style: TextStyle(fontSize: 11, color: Color(0xFFB45309), fontWeight: FontWeight.w600)),
                                        style: OutlinedButton.styleFrom(
                                          side: const BorderSide(color: Color(0xFFD97706)),
                                          padding: const EdgeInsets.symmetric(vertical: 6),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],

                          // Sub-panel for Offline MBTiles
                          if (basemap.isOffline) ...[
                            const SizedBox(height: 6),

                            // Import an MBTiles file (the offline map download was removed)
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF0284C7),
                                      side: const BorderSide(color: Color(0xFF0284C7)),
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: () => _pickAndLoadMbtiles(context, ref),
                                    icon: const Icon(Icons.file_open, size: 15),
                                    label: const Text(
                                      'Impor MBTiles',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                              ),
                            ),
                            const SizedBox(height: 10),

                            FutureBuilder<String?>(
                              future: basemapNotifier.legacyGlobalPath(),
                              builder: (context, snapshot) {
                                final path = snapshot.data;
                                if (path == null ||
                                    basemap.projectOfflineMaps.any(
                                      (m) => m.filePath == path,
                                    )) {
                                  return const SizedBox.shrink();
                                }
                                return TextButton.icon(
                                  icon: const Icon(Icons.add_link, size: 16),
                                  label: const Text(
                                    'Tambahkan peta lama ke proyek ini',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                  onPressed: () => pickProjectFile(
                                    context,
                                    ref,
                                    mbtilesOnly: true,
                                    existingPath: path,
                                  ),
                                );
                              },
                            ),
                            // List of Registered Offline MBTiles for this project
                            const Text(
                              'DAFTAR PETA OFFLINE PROYEK INI:',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B),
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            if (basemap.projectOfflineMaps.isEmpty) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: const Text(
                                  'Belum ada peta offline untuk proyek ini.\nTekan "Impor MBTiles" di atas.',
                                  style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ] else ...[
                              ...basemap.projectOfflineMaps.map((meta) {
                                final isActive = basemap.activeMbtilesPath == meta.filePath;
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  decoration: BoxDecoration(
                                    color: isActive ? const Color(0xFFF0FDF4) : Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isActive ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                                      width: isActive ? 1.5 : 1,
                                    ),
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                                    leading: Radio<String>(
                                      value: meta.id,
                                      // ignore: deprecated_member_use
                                      groupValue: isActive ? meta.id : null,
                                      activeColor: const Color(0xFF10B981),
                                      // ignore: deprecated_member_use
                                      onChanged: (_) => basemapNotifier.selectOfflineBasemap(meta),
                                    ),
                                    title: Text(
                                      meta.name,
                                      style: TextStyle(
                                        color: const Color(0xFF0F172A),
                                        fontSize: 12,
                                        fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      '${meta.source} • z${meta.minZoom}-${meta.maxZoom} • ${meta.formattedFileSize}',
                                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 10),
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFEF4444)),
                                      tooltip: 'Hapus Peta Offline',
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(),
                                      onPressed: () => _confirmDeleteOfflineBasemap(context, ref, meta),
                                    ),
                                    onTap: () => basemapNotifier.selectOfflineBasemap(meta),
                                  ),
                                );
                              }),
                            ],
                          ],

                          const SizedBox(height: 8),

                          // Attribution
                          Padding(
                            padding: const EdgeInsets.only(top: 6, left: 2, right: 2),
                            child: Text(
                              basemap.activeAttribution,
                              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Opacity Slider
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(
                        children: [
                          const Text(
                            'Opacity',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                          ),
                          Expanded(
                            child: Slider(
                              value: layerState.baseMapOpacity,
                              min: 0.2,
                              max: 1.0,
                              divisions: 8,
                              activeColor: const Color(0xFF10B981),
                              inactiveColor: const Color(0xFFE2E8F0),
                              label: '${(layerState.baseMapOpacity * 100).toInt()}%',
                              onChanged: (val) => notifier.setBaseMapOpacity(val),
                            ),
                          ),
                          Text(
                            '${(layerState.baseMapOpacity * 100).toInt()}%',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),

                  // 2. IMPORTED LAYERS
                  _buildSectionHeader(
                    (importedLayersAsync.valueOrNull?.isNotEmpty ?? false)
                        ? 'IMPORTED LAYERS (${importedLayersAsync.valueOrNull!.length})'
                        : 'IMPORTED LAYERS',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.visibility, size: 16, color: Color(0xFF64748B)),
                          tooltip: 'Tampilkan Semua Layer',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () {
                            notifier.enableImportedOverlays();
                            ref.read(importedLayersProvider.notifier).setAllLayersVisibility(true);
                          },
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.visibility_off, size: 16, color: Color(0xFF94A3B8)),
                          tooltip: 'Sembunyikan Semua Layer',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => ref.read(importedLayersProvider.notifier).setAllLayersVisibility(false),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF10B981),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.add, size: 14),
                          label: const Text('Impor', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          onPressed: () => _pickAndImportFile(context, ref),
                        ),
                      ],
                    ),
                  ),
                  importedLayersAsync.when(
                    data: (layers) {
                      if (layers.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.info_outline, color: Color(0xFF94A3B8), size: 18),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Belum ada layer yang diimpor. Tekan "Impor" di atas untuk memuat KML, KMZ, GeoJSON, GPX, atau GeoPDF.',
                                    style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: layers.length,
                        onReorder: (oldIndex, newIndex) {
                          ref.read(importedLayersProvider.notifier).reorderLayers(oldIndex, newIndex);
                        },
                        itemBuilder: (ctx, idx) {
                          final l = layers[idx];
                          final layersNotifier = ref.read(importedLayersProvider.notifier);
                          return _ImportedLayerRow(
                            key: ValueKey(l.id ?? idx),
                            layer: l,
                            index: idx,
                            onToggleVisible: () async {
                              if (l.id == null) return;
                              try {
                                if (!l.isVisible) {
                                  notifier.enableImportedOverlays();
                                }
                                await layersNotifier.toggleVisibility(l.id!);
                              } catch (error) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Gagal menampilkan GeoPDF: $error')),
                                  );
                                }
                              }
                            },
                            onToggleAttributes: () {
                              if (l.id != null) layersNotifier.toggleShowAttributes(l.id!);
                            },
                            onOpacityChanged: (val) {
                              if (l.id != null) layersNotifier.setOpacity(l.id!, val);
                            },
                            onRename: () => _showRenameDialog(context, ref, l),
                            onPickColor: () => _showLayerColorPicker(context, ref, l),
                            onZoom: onZoomToLayer == null
                                ? null
                                : () {
                                    Navigator.pop(context);
                                    onZoomToLayer!(l);
                                  },
                            onDelete: () => _confirmDeleteLayer(context, ref, l),
                          );
                        },
                      );
                    },
                    loading: () => const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())),
                    error: (e, _) => Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Text('Gagal memuat layer: $e', style: const TextStyle(color: Color(0xFFDC2626), fontSize: 11)),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 3. SURVEYED POLYGONS / GIS AREAS
                  _buildSectionHeader(
                    'SURVEYED POLYGONS & AREAS',
                    trailing: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF10B981),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.add_box, size: 14),
                      label: const Text('+ Polygon', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      onPressed: () {
                        Navigator.pop(context);
                        ref.read(polygonMarkingProvider.notifier).startMarking();
                      },
                    ),
                  ),
                  _LayerTile(
                    title: 'Tampilkan Semua Polygon',
                    subtitle: 'Batas plot dan area survey GIS',
                    icon: Icons.crop_square,
                    value: layerState.showAreas,
                    onChanged: (_) => notifier.toggleAreas(),
                  ),
                  areasAsync.when(
                    data: (areas) {
                      if (areas.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return _CategoryChecklistTile<PolygonFeature>(
                        title: 'Checklist Area (${layerState.visibleAreaIds.length}/${areas.length})',
                        items: areas,
                        getId: (a) => a.id,
                        getTitle: (a) => a.name,
                        getSubtitle: (a) => '${a.formattedArea} • ${a.category}',
                        isChecked: (id) => layerState.isItemChecked(LayerItemType.area, id),
                        onToggleItem: (id) => notifier.toggleItem(LayerItemType.area, id),
                        onSelectAll: () => notifier.selectAllInCategory(
                          LayerItemType.area,
                          areas.map((a) => a.id).whereType<int>(),
                        ),
                        onClearAll: () => notifier.clearCategory(LayerItemType.area),
                        leadingBuilder: (area) => Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: area.fillColor,
                            border: Border.all(color: area.strokeColor, width: 2),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        trailingBuilder: (area) => IconButton(
                          icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFEF4444)),
                          tooltip: 'Hapus Polygon',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: () async {
                            if (area.id != null) {
                              if (layerState.isItemChecked(LayerItemType.area, area.id)) {
                                notifier.toggleItem(LayerItemType.area, area.id!);
                              }
                              await ref.read(areasProvider.notifier).deleteArea(area.id!);
                            }
                          },
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (err, stack) => const SizedBox.shrink(),
                  ),

                  const SizedBox(height: 12),

                  // 4. GPS & LIVE SENSORS
                  _buildSectionHeader('GPS & LIVE SENSORS'),
                  _LayerTile(
                    title: 'Current Position Dot',
                    subtitle: 'Real-time GPS marker location',
                    icon: Icons.my_location,
                    value: layerState.showCurrentPosition,
                    onChanged: (_) => notifier.toggleCurrentPosition(),
                  ),
                  _LayerTile(
                    title: 'Accuracy Error Circle',
                    subtitle: 'Visual radius for GPS horizontal accuracy (m)',
                    icon: Icons.radar,
                    value: layerState.showAccuracyCircle,
                    onChanged: (_) => notifier.toggleAccuracyCircle(),
                  ),
                  _LayerTile(
                    title: 'Heading / Direction Cone',
                    subtitle: 'Device heading / Course vector',
                    icon: Icons.navigation,
                    value: layerState.showHeadingCone,
                    onChanged: (_) => notifier.toggleHeadingCone(),
                  ),

                  const SizedBox(height: 12),

                  // 5. TRACKS
                  _buildSectionHeader('TRACKS'),
                  _LayerTile(
                    title: 'Active Recording Track',
                    subtitle: 'Real-time smoothed GNSS polyline',
                    icon: Icons.timeline,
                    value: layerState.showActiveTrack,
                    onChanged: (_) => notifier.toggleActiveTrack(),
                  ),
                  _LayerTile(
                    title: 'Viewed Track from Database',
                    subtitle: 'Inspect saved track line',
                    icon: Icons.route,
                    value: layerState.showViewedTrack,
                    onChanged: (_) => notifier.toggleViewedTrack(),
                  ),
                  tracksAsync.when(
                    data: (tracks) {
                      if (tracks.isEmpty) return const SizedBox.shrink();
                      return _CategoryChecklistTile<Track>(
                        title: 'Checklist Track (${layerState.visibleTrackIds.length}/${tracks.length})',
                        items: tracks,
                        getId: (t) => t.id,
                        getTitle: (t) => t.name,
                        getSubtitle: (t) => '${(t.distance / 1000).toStringAsFixed(2)} km',
                        isChecked: (id) => layerState.isItemChecked(LayerItemType.track, id),
                        onToggleItem: (id) => notifier.toggleItem(LayerItemType.track, id),
                        onSelectAll: () => notifier.selectAllInCategory(
                          LayerItemType.track,
                          tracks.map((t) => t.id).whereType<int>(),
                        ),
                        onClearAll: () => notifier.clearCategory(LayerItemType.track),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),

                  const SizedBox(height: 12),

                  // 6. FIELD GIS FEATURES
                  _buildSectionHeader('FEATURES'),
                  _LayerTile(
                    title: 'Waypoints',
                    subtitle: 'Survey points & checkpoints',
                    icon: Icons.flag,
                    value: layerState.showWaypoints,
                    onChanged: (_) => notifier.toggleWaypoints(),
                  ),
                  waypointsAsync.when(
                    data: (waypoints) {
                      if (waypoints.isEmpty) return const SizedBox.shrink();
                      return _CategoryChecklistTile<Waypoint>(
                        title: 'Checklist Waypoint (${layerState.visibleWaypointIds.length}/${waypoints.length})',
                        items: waypoints,
                        getId: (w) => w.id,
                        getTitle: (w) => w.name,
                        getSubtitle: (w) => w.category,
                        isChecked: (id) => layerState.isItemChecked(LayerItemType.waypoint, id),
                        onToggleItem: (id) => notifier.toggleItem(LayerItemType.waypoint, id),
                        onSelectAll: () => notifier.selectAllInCategory(
                          LayerItemType.waypoint,
                          waypoints.map((w) => w.id).whereType<int>(),
                        ),
                        onClearAll: () => notifier.clearCategory(LayerItemType.waypoint),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                  _LayerTile(
                    title: 'Field Markings',
                    subtitle: 'Field observations & quick marks',
                    icon: Icons.pin_drop,
                    value: layerState.showFieldMarkings,
                    onChanged: (_) => notifier.toggleFieldMarkings(),
                  ),
                  markingsAsync.when(
                    data: (markings) {
                      if (markings.isEmpty) return const SizedBox.shrink();
                      return _CategoryChecklistTile<FieldMarking>(
                        title: 'Checklist Titik Survei (${layerState.visibleFieldMarkingIds.length}/${markings.length})',
                        items: markings,
                        getId: (m) => m.id,
                        getTitle: (m) => m.title,
                        getSubtitle: (m) => m.category,
                        isChecked: (id) => layerState.isItemChecked(LayerItemType.fieldMarking, id),
                        onToggleItem: (id) => notifier.toggleItem(LayerItemType.fieldMarking, id),
                        onSelectAll: () => notifier.selectAllInCategory(
                          LayerItemType.fieldMarking,
                          markings.map((m) => m.id).whereType<int>(),
                        ),
                        onClearAll: () => notifier.clearCategory(LayerItemType.fieldMarking),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                  _LayerTile(
                    title: 'Geo-Photo Badges',
                    subtitle: 'Indicator for marks containing photos',
                    icon: Icons.camera_alt,
                    value: layerState.showGeoPhotosBadge,
                    onChanged: (_) => notifier.toggleGeoPhotosBadge(),
                  ),
                  _LayerTile(
                    title: 'Lines & Roads',
                    subtitle: 'Surveyed GIS polyline features',
                    icon: Icons.show_chart,
                    value: layerState.showLines,
                    onChanged: (_) => notifier.toggleLines(),
                  ),
                  linesAsync.when(
                    data: (lines) {
                      if (lines.isEmpty) return const SizedBox.shrink();
                      return _CategoryChecklistTile<LineFeature>(
                        title: 'Checklist Garis (${layerState.visibleLineIds.length}/${lines.length})',
                        items: lines,
                        getId: (l) => l.id,
                        getTitle: (l) => l.name,
                        getSubtitle: (l) => '${l.formattedLength} • ${l.category}',
                        isChecked: (id) => layerState.isItemChecked(LayerItemType.line, id),
                        onToggleItem: (id) => notifier.toggleItem(LayerItemType.line, id),
                        onSelectAll: () => notifier.selectAllInCategory(
                          LayerItemType.line,
                          lines.map((l) => l.id).whereType<int>(),
                        ),
                        onClearAll: () => notifier.clearCategory(LayerItemType.line),
                        leadingBuilder: (l) => Container(
                          width: 14,
                          height: 4,
                          decoration: BoxDecoration(
                            color: l.color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                  _LayerTile(
                    title: 'Label Nama Objek',
                    subtitle: 'Tampilkan nama pada titik, garis, & area',
                    icon: Icons.label_outline,
                    value: layerState.showFeatureLabels,
                    onChanged: (_) => notifier.toggleFeatureLabels(),
                  ),

                  const SizedBox(height: 12),

                  // 7. TERRAIN LAYERS (PHASE 7)
                  _buildSectionHeader('TERRAIN'),
                  _LayerTile(
                    title: 'Garis Kontur',
                    subtitle: 'Kontur elevasi untuk area peta yang terlihat',
                    icon: Icons.terrain,
                    value: layerState.showContour,
                    onChanged: (_) => notifier.setContour(!layerState.showContour),
                  ),
                  if (layerState.showContour) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(
                        children: [
                          const Text(
                            'Contour Opacity',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                          ),
                          Expanded(
                            child: Slider(
                              value: layerState.contourOpacity,
                              min: 0.2,
                              max: 1.0,
                              divisions: 8,
                              activeColor: const Color(0xFF10B981),
                              inactiveColor: const Color(0xFFE2E8F0),
                              label: '${(layerState.contourOpacity * 100).toInt()}%',
                              onChanged: (val) => notifier.setContourOpacity(val),
                            ),
                          ),
                          Text(
                            '${(layerState.contourOpacity * 100).toInt()}%',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  _LayerTile(
                    title: 'Hillshade Relief',
                    subtitle: 'Topographic shaded relief overlay',
                    icon: Icons.landscape,
                    value: layerState.showHillshade,
                    onChanged: (_) => notifier.toggleHillshade(),
                  ),
                  if (layerState.showHillshade) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(
                        children: [
                          const Text(
                            'Hillshade Opacity',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                          ),
                          Expanded(
                            child: Slider(
                              value: layerState.hillshadeOpacity,
                              min: 0.1,
                              max: 1.0,
                              divisions: 9,
                              activeColor: const Color(0xFF10B981),
                              inactiveColor: const Color(0xFFE2E8F0),
                              label: '${(layerState.hillshadeOpacity * 100).toInt()}%',
                              onChanged: (val) => notifier.setHillshadeOpacity(val),
                            ),
                          ),
                          Text(
                            '${(layerState.hillshadeOpacity * 100).toInt()}%',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteOfflineBasemap(
    BuildContext context,
    WidgetRef ref,
    OfflineBasemapMeta meta,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        title: const Text(
          'Hapus Peta Offline',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          'Apakah Anda yakin ingin menghapus peta offline "${meta.name}" (${meta.formattedFileSize})?',
          style: const TextStyle(color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Batal',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirm == true && context.mounted) {
      try {
        final deleted = await ref
            .read(basemapProvider.notifier)
            .deleteOfflineBasemap(meta.id);
        if (!deleted) {
          throw StateError('Peta tidak ditemukan pada proyek aktif.');
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF10B981),
              content: Text('Peta offline "${meta.name}" berhasil dihapus'),
            ),
          );
        }
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFEF4444),
              content: Text('Gagal menghapus peta: $error'),
            ),
          );
        }
      }
    }
  }

  Future<void> _showMaptilerApiKeyDialog(BuildContext context, WidgetRef ref, String? currentKey) async {
    final controller = TextEditingController(text: currentKey ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        title: const Row(
          children: [
            Icon(Icons.vpn_key, color: Color(0xFF0284C7), size: 20),
            SizedBox(width: 8),
            Text('MapTiler API Key', style: TextStyle(color: Color(0xFF0F172A), fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Masukkan API key dari akun MapTiler Anda (cloud.maptiler.com) untuk mengaktifkan basemap online.',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13, fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: 'e.g. sk_xxxxxxxxxxxxxxxx',
                hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                ),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.clear, size: 16, color: Color(0xFF64748B)),
                  onPressed: () => controller.clear(),
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (currentKey != null && currentKey.isNotEmpty)
            TextButton(
              onPressed: () async {
                await ref.read(basemapProvider.notifier).clearMaptilerApiKey();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Hapus Kunci', style: TextStyle(color: Color(0xFFEF4444))),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () async {
              await ref.read(basemapProvider.notifier).setMaptilerApiKey(controller.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Simpan', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndLoadMbtiles(BuildContext context, WidgetRef ref) async {
    final result = await pickProjectFile(context, ref, mbtilesOnly: true);
    if (result != null &&
        context.mounted &&
        ref.read(activeProjectProvider).valueOrNull?.id == result.project.id &&
        onZoomToLayer != null) {
      Navigator.pop(context);
    }
  }

  Future<void> _pickAndImportFile(BuildContext context, WidgetRef ref) async {
    final result = await pickProjectFile(context, ref);
    if (result == null ||
        !context.mounted ||
        ref.read(activeProjectProvider).valueOrNull?.id != result.project.id) {
      return;
    }
    if (onZoomToLayer != null &&
        (result.basemap != null || result.layer?.bounds != null)) {
      Navigator.pop(context);
      if (result.layer != null) onZoomToLayer!(result.layer!);
    }
  }

  Future<void> _confirmDeleteLayer(BuildContext context, WidgetRef ref, ImportedMapLayer layer) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        title: const Text('Hapus Layer', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold)),
        content: Text(
          'Apakah Anda yakin ingin menghapus layer "${layer.name}"?',
          style: const TextStyle(color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirm == true && layer.id != null) {
      await ref.read(importedLayersProvider.notifier).deleteLayer(layer.id!);
    }
  }

  Future<void> _showLayerColorPicker(BuildContext context, WidgetRef ref, ImportedMapLayer layer) async {
    final presets = <String, Color>{
      'Hijau': const Color(0xFF10B981),
      'Biru': const Color(0xFF0284C7),
      'Merah': const Color(0xFFEF4444),
      'Kuning': const Color(0xFFF59E0B),
      'Orange': const Color(0xFFF97316),
      'Ungu': const Color(0xFF8B5CF6),
      'Cyan': const Color(0xFF06B6D4),
      'Pink': const Color(0xFFEC4899),
      'Hitam': const Color(0xFF0F172A),
      'Abu-abu': const Color(0xFF64748B),
    };

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: (layer.color ?? const Color(0xFF10B981)).withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.palette, color: layer.color ?? const Color(0xFF10B981), size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'WARNA: ${layer.name}',
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 14, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Pilih warna kustom untuk layer peta ini (tidak mengubah file sumber):',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: presets.entries.map((entry) {
                final isSelected = layer.color?.toARGB32() == entry.value.toARGB32();
                return InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    if (layer.id != null) {
                      ref.read(importedLayersProvider.notifier).setLayerColor(layer.id!, entry.value);
                    }
                    Navigator.pop(ctx);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: entry.value,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
                            width: isSelected ? 3 : 1.5,
                          ),
                          boxShadow: isSelected
                              ? [BoxShadow(color: entry.value.withValues(alpha: 0.4), blurRadius: 8, offset: const Offset(0, 2))]
                              : null,
                        ),
                        child: isSelected
                            ? Icon(
                                Icons.check,
                                size: 20,
                                color: entry.value == const Color(0xFFFFFFFF) || entry.value == const Color(0xFFF59E0B)
                                    ? Colors.black87
                                    : Colors.white,
                              )
                            : null,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        entry.key,
                        style: TextStyle(
                          color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF64748B),
                          fontSize: 9.5,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh, size: 14),
              label: const Text('Gunakan Default Sumber File', style: TextStyle(fontSize: 11)),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF475569),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              onPressed: () {
                if (layer.id != null) {
                  ref.read(importedLayersProvider.notifier).setLayerColor(layer.id!, null);
                }
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('TUTUP', style: TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _showRenameDialog(BuildContext context, WidgetRef ref, ImportedMapLayer layer) async {
    final controller = TextEditingController(text: layer.name);
    final formKey = GlobalKey<FormState>();

    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        title: const Text('Ganti Nama Layer', style: TextStyle(color: Color(0xFF0F172A), fontSize: 16, fontWeight: FontWeight.bold)),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
            decoration: InputDecoration(
              labelText: 'Nama Layer',
              labelStyle: const TextStyle(color: Color(0xFF64748B)),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
              ),
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Nama tidak boleh kosong' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('BATAL', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () {
              if (formKey.currentState?.validate() == true) {
                Navigator.pop(ctx, controller.text.trim());
              }
            },
            child: const Text('SIMPAN', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (newName != null && newName.isNotEmpty && layer.id != null) {
      await ref.read(importedLayersProvider.notifier).renameLayer(layer.id!, newName);
    }
  }

  Widget _buildSectionHeader(String title, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6, left: 4, right: 4),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color(0xFF64748B),
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 1,
              color: const Color(0xFFE2E8F0),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing,
          ],
        ],
      ),
    );
  }
}

class _CategoryChecklistTile<T> extends StatelessWidget {
  final String title;
  final List<T> items;
  final int? Function(T item) getId;
  final String Function(T item) getTitle;
  final String Function(T item) getSubtitle;
  final bool Function(int id) isChecked;
  final ValueChanged<int> onToggleItem;
  final VoidCallback onSelectAll;
  final VoidCallback onClearAll;
  final Widget Function(T item)? leadingBuilder;
  final Widget Function(T item)? trailingBuilder;

  const _CategoryChecklistTile({
    required this.title,
    required this.items,
    required this.getId,
    required this.getTitle,
    required this.getSubtitle,
    required this.isChecked,
    required this.onToggleItem,
    required this.onSelectAll,
    required this.onClearAll,
    this.leadingBuilder,
    this.trailingBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 8, right: 2, bottom: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
          childrenPadding: const EdgeInsets.only(bottom: 6),
          dense: true,
          visualDensity: VisualDensity.compact,
          title: Text(
            title,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
              child: Row(
                children: [
                  TextButton(
                    onPressed: onSelectAll,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF059669),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Pilih Semua', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onClearAll,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Kosongkan', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            ...items.map((item) {
              final id = getId(item);
              final checked = id != null && isChecked(id);
              return CheckboxListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                activeColor: const Color(0xFF10B981),
                value: checked,
                onChanged: id == null ? null : (_) => onToggleItem(id),
                title: Row(
                  children: [
                    if (leadingBuilder != null) ...[
                      leadingBuilder!(item),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        getTitle(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  getSubtitle(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                ),
                secondary: trailingBuilder?.call(item),
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// One imported layer in the Layer Manager.
///
/// Collapsed it is a single line (type, name, short info, visibility switch),
/// so many layers fit on screen. Tapping the line opens the controls that are
/// used less often: rename, colour, zoom, attribute labels, opacity, delete.
class _ImportedLayerRow extends StatefulWidget {
  const _ImportedLayerRow({
    super.key,
    required this.layer,
    required this.index,
    required this.onToggleVisible,
    required this.onToggleAttributes,
    required this.onOpacityChanged,
    required this.onRename,
    required this.onPickColor,
    required this.onZoom,
    required this.onDelete,
  });

  final ImportedMapLayer layer;

  /// Position in the reorderable list (for the drag handle).
  final int index;
  final VoidCallback onToggleVisible;
  final VoidCallback onToggleAttributes;
  final ValueChanged<double> onOpacityChanged;
  final VoidCallback onRename;
  final VoidCallback onPickColor;

  /// Null when the sheet was opened without a map to zoom.
  final VoidCallback? onZoom;
  final VoidCallback onDelete;

  @override
  State<_ImportedLayerRow> createState() => _ImportedLayerRowState();
}

class _ImportedLayerRowState extends State<_ImportedLayerRow> {
  bool _expanded = false;

  static const Color _ink = Color(0xFF0F172A);
  static const Color _muted = Color(0xFF64748B);
  static const Color _faint = Color(0xFF94A3B8);
  static const Color _danger = Color(0xFFDC2626);

  @override
  Widget build(BuildContext context) {
    final l = widget.layer;
    final isMissing = l.hasMissingFile;
    final isGeoPdf = l.isGeoPdf;
    // Same green as the rest of the sheet for every layer type; red only
    // when the layer's file is missing.
    final accent = isMissing ? const Color(0xFFEF4444) : const Color(0xFF10B981);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
      decoration: BoxDecoration(
        color: isMissing
            ? const Color(0xFFFEF2F2)
            : (_expanded ? const Color(0xFFF8FAFC) : Colors.white),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isMissing
              ? const Color(0xFFFCA5A5)
              : (_expanded ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: widget.index,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                      child: Icon(Icons.drag_indicator, size: 18, color: _faint),
                    ),
                  ),
                  _typeBadge(l, accent, isMissing, isGeoPdf),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: l.isVisible ? FontWeight.w700 : FontWeight.w500,
                            color: isMissing ? _danger : (l.isVisible ? _ink : _muted),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _summary(l, isMissing, isGeoPdf),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: isMissing ? _danger : _muted),
                        ),
                      ],
                    ),
                  ),
                  if (!isMissing)
                    Switch(
                      value: l.isVisible,
                      onChanged: (_) => widget.onToggleVisible(),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      activeThumbColor: accent,
                      activeTrackColor: const Color(0xFFA7F3D0),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, right: 6),
                    child: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: _faint,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) _details(l, isMissing, isGeoPdf, accent),
        ],
      ),
    );
  }

  /// Second line of the row: format and what the layer contains.
  String _summary(ImportedMapLayer l, bool isMissing, bool isGeoPdf) {
    if (isMissing) return 'File sumber hilang • Perlu diimpor ulang';
    if (isGeoPdf) {
      if (l.isVisible && !GeoPdfService.hasRenderedPage(l.renderedImagePath)) {
        return 'GEOPDF • Gambar gagal dimuat, coba aktifkan ulang';
      }
      return 'GEOPDF • Hal. ${(l.pageIndex ?? 0) + 1}';
    }
    final parts = <String>[
      if (l.polygonCount > 0) '${l.polygonCount} poligon',
      if (l.lineCount > 0) '${l.lineCount} garis',
      if (l.pointCount > 0) '${l.pointCount} titik',
    ];
    final content = parts.isEmpty ? '${l.totalFeatureCount} fitur' : parts.join(' • ');
    return '${l.fileType.toUpperCase()} • $content';
  }

  Widget _typeBadge(ImportedMapLayer l, Color accent, bool isMissing, bool isGeoPdf) {
    final highlighted = isMissing || l.isVisible;
    final icon = isGeoPdf
        ? Icons.picture_as_pdf
        : (l.fileType == 'kmz'
            ? Icons.archive
            : (l.fileType == 'geojson' ? Icons.schema : Icons.polyline));
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: highlighted ? accent.withValues(alpha: 0.12) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: highlighted ? accent : const Color(0xFFCBD5E1),
          width: 1.5,
        ),
      ),
      child: Icon(icon, size: 18, color: highlighted ? accent : _faint),
    );
  }

  Widget _details(ImportedMapLayer l, bool isMissing, bool isGeoPdf, Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 8, color: Color(0xFFE2E8F0)),
          Wrap(
            spacing: 2,
            children: [
              _action(Icons.edit_outlined, 'Nama', _muted, widget.onRename),
              if (!isMissing && !isGeoPdf)
                _action(Icons.palette_outlined, 'Warna', l.color ?? const Color(0xFF0284C7), widget.onPickColor),
              if (!isMissing && widget.onZoom != null)
                _action(Icons.zoom_in, 'Zoom', const Color(0xFF0284C7), widget.onZoom!),
              _action(Icons.delete_outline, 'Hapus', const Color(0xFFEF4444), widget.onDelete),
            ],
          ),
          if (!isMissing && !isGeoPdf)
            Row(
              children: [
                Icon(
                  Icons.label_outline,
                  size: 15,
                  color: l.showAttributes ? accent : _faint,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Tampilkan Atribut',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF334155), fontWeight: FontWeight.w500),
                  ),
                ),
                Switch(
                  value: l.showAttributes,
                  onChanged: (_) => widget.onToggleAttributes(),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  activeThumbColor: accent,
                  activeTrackColor: const Color(0xFFA7F3D0),
                ),
              ],
            ),
          if (!isMissing)
            Row(
              children: [
                const Text('Opacity', style: TextStyle(fontSize: 11, color: _muted)),
                Expanded(
                  child: Slider(
                    value: l.opacity,
                    min: 0.1,
                    max: 1.0,
                    divisions: 9,
                    label: '${(l.opacity * 100).toInt()}%',
                    activeColor: accent,
                    inactiveColor: const Color(0xFFE2E8F0),
                    onChanged: widget.onOpacityChanged,
                  ),
                ),
                Text(
                  '${(l.opacity * 100).toInt()}%',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _ink),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _action(IconData icon, String label, Color color, VoidCallback onTap) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
      onPressed: onTap,
    );
  }
}

class _BasemapCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isActive;
  final Color activeColor;
  final String? badgeText;
  final VoidCallback onTap;

  const _BasemapCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isActive,
    required this.activeColor,
    this.badgeText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFFECFDF5) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isActive ? activeColor : const Color(0xFFE2E8F0),
            width: isActive ? 1.6 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: isActive ? activeColor.withValues(alpha: 0.15) : const Color(0x080F172A),
              blurRadius: isActive ? 8 : 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: isActive ? activeColor.withValues(alpha: 0.15) : const Color(0xFFF1F5F9),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 16,
                    color: isActive ? activeColor : const Color(0xFF64748B),
                  ),
                ),
                if (isActive)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: activeColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: activeColor, width: 0.8),
                    ),
                    child: Text(
                      badgeText ?? 'AKTIF',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: activeColor,
                        letterSpacing: 0.5,
                      ),
                    ),
                  )
                else
                  const Icon(
                    Icons.radio_button_unchecked,
                    size: 14,
                    color: Color(0xFFCBD5E1),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                color: const Color(0xFF0F172A),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
                color: isActive ? const Color(0xFF047857) : const Color(0xFF64748B),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _LayerTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _LayerTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(icon, color: value ? const Color(0xFF0284C7) : const Color(0xFF94A3B8)),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: value ? FontWeight.bold : FontWeight.normal,
          fontSize: 13.5,
          color: const Color(0xFF0F172A),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
      ),
      trailing: Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: const Color(0xFF10B981),
        activeTrackColor: const Color(0xFFA7F3D0),
      ),
      onTap: () => onChanged(!value),
    );
  }
}
