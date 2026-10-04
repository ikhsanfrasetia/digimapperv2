import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../domain/providers/layer_manager_provider.dart';
import '../../domain/models/imported_map_layer.dart';
import '../../domain/providers/imported_layers_provider.dart';
import '../../domain/models/tile_source_config.dart';
import '../../domain/models/basemap_state.dart';
import '../../domain/providers/basemap_provider.dart';
import '../../domain/models/offline_basemap_meta.dart';
import '../../domain/models/offline_download_job.dart';
import '../../domain/providers/map_download_provider.dart';
import 'offline_map_download_dialog.dart';
import 'download_progress_sheet.dart';
import '../../../gis/domain/providers/gis_providers.dart';
import '../../../gis/domain/providers/polygon_marking_provider.dart';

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
    final downloadJob = ref.watch(mapDownloadProvider);
    final importedLayersAsync = ref.watch(importedLayersProvider);
    final areasAsync = ref.watch(areasProvider);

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

                            // Active Download Banner (if active/downloading/paused)
                            if (downloadJob != null &&
                                (downloadJob.status == OfflineDownloadStatus.downloading ||
                                    downloadJob.status == OfflineDownloadStatus.paused)) ...[
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: (downloadJob.status == OfflineDownloadStatus.paused
                                          ? const Color(0xFFFFFBEB)
                                          : const Color(0xFFF0F9FF)),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: (downloadJob.status == OfflineDownloadStatus.paused
                                        ? const Color(0xFFFDE68A)
                                        : const Color(0xFFBAE6FD)),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      downloadJob.status == OfflineDownloadStatus.paused ? Icons.pause_circle_outline : Icons.downloading,
                                      color: downloadJob.status == OfflineDownloadStatus.paused
                                          ? const Color(0xFFD97706)
                                          : const Color(0xFF0284C7),
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Unduhan: ${downloadJob.name}',
                                            style: const TextStyle(
                                              color: Color(0xFF0F172A),
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${downloadJob.progressPercentage.toStringAsFixed(0)}% • ${downloadJob.downloadedTiles}/${downloadJob.totalTiles} tile',
                                            style: const TextStyle(color: Color(0xFF64748B), fontSize: 10.5),
                                          ),
                                        ],
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => DownloadProgressSheet.show(context),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(0xFF0284C7),
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text('Lihat', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // Action Buttons: Unduh Peta Offline & Impor File
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: () {
                                      final bounds = currentBounds ??
                                          LatLngBounds(
                                            const LatLng(-6.25, 106.75),
                                            const LatLng(-6.15, 106.85),
                                          );
                                      OfflineMapDownloadDialog.show(context, bounds: bounds);
                                    },
                                    icon: const Icon(Icons.download_for_offline, size: 15),
                                    label: const Text(
                                      'Unduh Peta',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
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
                              ],
                            ),
                            const SizedBox(height: 10),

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
                                  'Belum ada peta offline untuk proyek ini.\nTekan "Unduh Peta" atau "Impor MBTiles" di atas.',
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

                          // Cache Indicator
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.cached, size: 18, color: Color(0xFF10B981)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Cache Basemap Otomatis',
                                        style: TextStyle(
                                          color: Color(0xFF0F172A),
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        'Tersimpan: ${basemap.formattedCacheSize} (${basemap.cachedTileCount} tile)',
                                        style: const TextStyle(color: Color(0xFF64748B), fontSize: 10),
                                      ),
                                    ],
                                  ),
                                ),
                                if (basemap.cachedTileCount > 0)
                                  TextButton(
                                    onPressed: () => _confirmClearCache(context, ref),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFFD97706),
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text('Hapus', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  ),
                              ],
                            ),
                          ),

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
                    'IMPORTED LAYERS',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.visibility, size: 16, color: Color(0xFF64748B)),
                          tooltip: 'Tampilkan Semua Layer',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => ref.read(importedLayersProvider.notifier).setAllLayersVisibility(true),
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
                                    'Belum ada layer yang diimpor. Tekan "Impor" di atas untuk memuat KML, KMZ, GeoJSON, atau GeoPDF.',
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
                          final isMissing = l.hasMissingFile;
                          final isGeoPdf = l.isGeoPdf;
                          final countStr = isGeoPdf
                              ? 'Hal. ${(l.pageIndex ?? 0) + 1} • ${l.crs ?? "Georeferenced"}'
                              : '${l.polygonCount} poly • ${l.lineCount} lines • ${l.pointCount} pts';

                          return Container(
                            key: ValueKey(l.id ?? idx),
                            margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
                            decoration: BoxDecoration(
                              color: isMissing
                                  ? const Color(0xFFFEF2F2)
                                  : (l.isVisible ? const Color(0xFFF8FAFC) : Colors.white),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isMissing
                                    ? const Color(0xFFFCA5A5)
                                    : (l.isVisible
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFFE2E8F0)),
                                width: 1,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                                  leading: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ReorderableDragStartListener(
                                        index: idx,
                                        child: const Padding(
                                          padding: EdgeInsets.only(right: 6),
                                          child: Icon(Icons.drag_indicator, size: 18, color: Color(0xFF94A3B8)),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: (isMissing || isGeoPdf) ? null : () => _showLayerColorPicker(context, ref, l),
                                        child: Stack(
                                          alignment: Alignment.bottomRight,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(
                                                color: isMissing
                                                    ? const Color(0xFFFEE2E2)
                                                    : (isGeoPdf
                                                        ? const Color(0xFFFEF3C7)
                                                        : (l.color != null
                                                            ? l.color!.withValues(alpha: 0.15)
                                                            : (l.isVisible
                                                                ? const Color(0xFFECFDF5)
                                                                : const Color(0xFFF1F5F9)))),
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: isMissing
                                                      ? const Color(0xFFEF4444)
                                                      : (isGeoPdf
                                                          ? const Color(0xFFD97706)
                                                          : (l.color ?? (l.isVisible ? const Color(0xFF10B981) : const Color(0xFFCBD5E1)))),
                                                  width: 1.5,
                                                ),
                                              ),
                                              child: Icon(
                                                isGeoPdf
                                                    ? Icons.picture_as_pdf
                                                    : (l.fileType == 'kmz'
                                                        ? Icons.archive
                                                        : (l.fileType == 'geojson' ? Icons.schema : Icons.polyline)),
                                                color: isMissing
                                                    ? const Color(0xFFEF4444)
                                                    : (isGeoPdf
                                                        ? const Color(0xFFD97706)
                                                        : (l.color ?? (l.isVisible ? const Color(0xFF10B981) : const Color(0xFF64748B)))),
                                                size: 18,
                                              ),
                                            ),
                                            if (!isMissing && !isGeoPdf)
                                              Container(
                                                width: 10,
                                                height: 10,
                                                decoration: BoxDecoration(
                                                  color: l.color ?? const Color(0xFF10B981),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(color: Colors.white, width: 1.5),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  title: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          l.name,
                                          style: TextStyle(
                                            fontWeight: l.isVisible ? FontWeight.bold : FontWeight.normal,
                                            fontSize: 13,
                                            color: isMissing ? const Color(0xFFDC2626) : const Color(0xFF0F172A),
                                          ),
                                        ),
                                      ),
                                      if (l.color != null && !isGeoPdf)
                                        Container(
                                          margin: const EdgeInsets.only(left: 4),
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: l.color!.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: l.color!, width: 0.8),
                                          ),
                                          child: Text(
                                            'Custom',
                                            style: TextStyle(fontSize: 8, color: l.color!, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                    ],
                                  ),
                                  subtitle: isMissing
                                      ? const Text(
                                          'File sumber hilang • Perlu diimpor ulang',
                                          style: TextStyle(fontSize: 10, color: Color(0xFFDC2626), fontWeight: FontWeight.bold),
                                        )
                                      : Text(
                                          '${isGeoPdf ? "GEOPDF" : l.fileType.toUpperCase()} • $countStr • z:${l.zIndex}',
                                          style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                        ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (!isMissing)
                                        Switch(
                                          value: l.isVisible,
                                          onChanged: (_) => ref
                                              .read(importedLayersProvider.notifier)
                                              .toggleVisibility(l.id!),
                                          activeThumbColor: isGeoPdf ? const Color(0xFFD97706) : (l.color ?? const Color(0xFF10B981)),
                                          activeTrackColor: isGeoPdf ? const Color(0xFFFDE68A) : const Color(0xFFA7F3D0),
                                        ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFEF4444)),
                                        tooltip: 'Hapus Layer',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _confirmDeleteLayer(context, ref, l),
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                                  child: Row(
                                    children: [
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          foregroundColor: const Color(0xFF64748B),
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        icon: const Icon(Icons.edit_outlined, size: 13),
                                        label: const Text('Nama', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                                        onPressed: () => _showRenameDialog(context, ref, l),
                                      ),
                                      if (!isMissing && !isGeoPdf) ...[
                                        const SizedBox(width: 8),
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            foregroundColor: l.color ?? const Color(0xFF0284C7),
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          icon: Icon(
                                            Icons.palette_outlined,
                                            size: 13,
                                            color: l.color ?? const Color(0xFF0284C7),
                                          ),
                                          label: const Text('Warna', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                                          onPressed: () => _showLayerColorPicker(context, ref, l),
                                        ),
                                      ],
                                      if (!isMissing) ...[
                                        const SizedBox(width: 8),
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            foregroundColor: const Color(0xFF0284C7),
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          icon: const Icon(Icons.zoom_in, size: 14),
                                          label: const Text('Zoom', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                                          onPressed: () {
                                            Navigator.pop(context);
                                            onZoomToLayer?.call(l);
                                          },
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (l.isVisible && !isMissing) ...[
                                  if (!isGeoPdf)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.label_outline,
                                                size: 15,
                                                color: l.showAttributes ? (l.color ?? const Color(0xFF10B981)) : const Color(0xFF94A3B8),
                                              ),
                                              const SizedBox(width: 8),
                                              const Text(
                                                'Tampilkan Atribut',
                                                style: TextStyle(fontSize: 11.5, color: Color(0xFF334155), fontWeight: FontWeight.w500),
                                              ),
                                            ],
                                          ),
                                          SizedBox(
                                            height: 28,
                                            child: Switch(
                                              value: l.showAttributes,
                                              onChanged: (_) {
                                                if (l.id != null) {
                                                  ref.read(importedLayersProvider.notifier).toggleShowAttributes(l.id!);
                                                }
                                              },
                                              activeThumbColor: l.color ?? const Color(0xFF10B981),
                                              activeTrackColor: const Color(0xFFA7F3D0),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                                    child: Row(
                                      children: [
                                        const Text('Opacity', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                        Expanded(
                                          child: Slider(
                                            value: l.opacity,
                                            min: 0.1,
                                            max: 1.0,
                                            divisions: 9,
                                            label: '${(l.opacity * 100).toInt()}%',
                                            activeColor: isGeoPdf ? const Color(0xFFD97706) : (l.color ?? const Color(0xFF10B981)),
                                            inactiveColor: const Color(0xFFE2E8F0),
                                            onChanged: (val) {
                                              if (l.id != null) {
                                                ref.read(importedLayersProvider.notifier).setOpacity(l.id!, val);
                                              }
                                            },
                                          ),
                                        ),
                                        Text(
                                          '${(l.opacity * 100).toInt()}%',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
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
                      return Column(
                        children: areas.map((area) {
                          return ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                            leading: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: area.fillColor,
                                border: Border.all(color: area.strokeColor, width: 2),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            title: Text(
                              area.name,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                            ),
                            subtitle: Text(
                              '${area.formattedArea} • ${area.category}',
                              style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFEF4444)),
                              tooltip: 'Hapus Polygon',
                              onPressed: () async {
                                if (area.id != null) {
                                  await ref.read(areasProvider.notifier).deleteArea(area.id!);
                                }
                              },
                            ),
                          );
                        }).toList(),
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
                  _LayerTile(
                    title: 'Field Markings',
                    subtitle: 'Field observations & quick marks',
                    icon: Icons.pin_drop,
                    value: layerState.showFieldMarkings,
                    onChanged: (_) => notifier.toggleFieldMarkings(),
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
                    title: 'Contour 5 m',
                    subtitle: 'Detailed 5m elevation isolines',
                    icon: Icons.terrain,
                    value: layerState.showContour5m,
                    onChanged: (_) => notifier.toggleContour5m(),
                  ),
                  _LayerTile(
                    title: 'Contour 10 m',
                    subtitle: 'Standard 10m elevation isolines',
                    icon: Icons.terrain_outlined,
                    value: layerState.showContour10m,
                    onChanged: (_) => notifier.toggleContour10m(),
                  ),
                  if (layerState.showContour5m || layerState.showContour10m) ...[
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

  Future<void> _confirmDeleteOfflineBasemap(BuildContext context, WidgetRef ref, OfflineBasemapMeta meta) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        title: const Text('Hapus Peta Offline', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold)),
        content: Text(
          'Apakah Anda yakin ingin menghapus peta offline "${meta.name}" (${meta.formattedFileSize})?',
          style: const TextStyle(color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Color(0xFF64748B))),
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

    if (confirm == true) {
      await ref.read(basemapProvider.notifier).deleteOfflineBasemap(meta.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            content: Text('Peta offline "${meta.name}" berhasil dihapus'),
          ),
        );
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

  Future<void> _confirmClearCache(BuildContext context, WidgetRef ref) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        title: const Row(
          children: [
            Icon(Icons.cached, color: Color(0xFFD97706)),
            SizedBox(width: 8),
            Text('Hapus Cache Basemap?', style: TextStyle(color: Color(0xFF0F172A), fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Text(
          'Semua tile basemap online yang tersimpan secara lokal akan dihapus.\n\nFile Peta Offline (MBTiles) TIDAK akan terhapus.',
          style: TextStyle(color: Color(0xFF475569), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus Cache', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ref.read(basemapProvider.notifier).clearTileCache();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            content: const Text('Cache basemap online berhasil dibersihkan'),
          ),
        );
      }
    }
  }

  Future<void> _pickAndLoadMbtiles(BuildContext context, WidgetRef ref) async {
    final result = await FilePicker.pickFiles(type: FileType.any);
    if (result != null && result.files.single.path != null) {
      final path = result.files.single.path!;
      final success = await ref.read(basemapProvider.notifier).loadMbtiles(path);
      if (context.mounted) {
        if (success) {
          final state = ref.read(basemapProvider);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF10B981),
              content: Text('Berhasil memuat Offline Basemap: "${state.activeMbtilesName}" (${state.formattedFileSize})'),
            ),
          );
        } else {
          final err = ref.read(basemapProvider).errorMessage ?? 'Format file MBTiles tidak valid atau korup';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFEF4444),
              content: Text(err),
            ),
          );
        }
      }
    }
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
                backgroundColor: const Color(0xFF10B981),
                content: Text('Berhasil memuat Offline Basemap: "${state.activeMbtilesName}" (${state.formattedFileSize})'),
              ),
            );
          } else {
            final err = ref.read(basemapProvider).errorMessage ?? 'Format file MBTiles tidak valid atau korup';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: const Color(0xFFEF4444),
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
              backgroundColor: const Color(0xFF10B981),
              content: Text('Berhasil mengimpor "${layer.name}" (${layer.totalFeatureCount} fitur)!'),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          final msg = e is FormatException
              ? e.message
              : (e is FileSystemException ? e.message : 'File tidak valid atau format belum didukung');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFEF4444),
              content: Text('Gagal import: $msg'),
            ),
          );
        }
      }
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
