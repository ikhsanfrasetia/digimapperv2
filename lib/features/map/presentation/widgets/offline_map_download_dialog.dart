import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';

import '../../domain/models/tile_source_config.dart';
import '../../domain/services/tile_math_service.dart';
import '../../domain/providers/map_download_provider.dart';
import '../../../projects/domain/providers/project_providers.dart';
import 'download_progress_sheet.dart';

class OfflineMapDownloadDialog extends ConsumerStatefulWidget {
  final LatLngBounds initialBounds;

  const OfflineMapDownloadDialog({
    super.key,
    required this.initialBounds,
  });

  static Future<void> show(BuildContext context, {required LatLngBounds bounds}) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => OfflineMapDownloadDialog(initialBounds: bounds),
    );
  }

  @override
  ConsumerState<OfflineMapDownloadDialog> createState() => _OfflineMapDownloadDialogState();
}

class _OfflineMapDownloadDialogState extends ConsumerState<OfflineMapDownloadDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _customUrlController;

  late DownloadableTileSource _selectedSource;
  late RangeValues _zoomRange;
  late LatLngBounds _bounds;

  int _estimatedTiles = 0;
  String _estimatedSize = '0 KB';
  double _areaHectares = 0.0;

  @override
  void initState() {
    super.initState();
    final timestamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    _nameController = TextEditingController(text: 'Peta_Offline_$timestamp');
    _customUrlController = TextEditingController(text: 'https://tile.opentopomap.org/{z}/{x}/{y}.png');
    _selectedSource = TileSourceConfig.approvedSources.first;
    _zoomRange = const RangeValues(12, 16);
    _bounds = widget.initialBounds;

    _recalculateEstimates();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _customUrlController.dispose();
    super.dispose();
  }

  void _recalculateEstimates() {
    final minZ = _zoomRange.start.round();
    final maxZ = _zoomRange.end.round();

    _estimatedTiles = TileMathService.estimateTileCount(
      bounds: _bounds,
      minZoom: minZ,
      maxZoom: maxZ,
    );

    _estimatedSize = TileMathService.formatBytes(
      TileMathService.estimateStorageBytes(tileCount: _estimatedTiles),
    );

    _areaHectares = TileMathService.calculateAreaHectares(_bounds);
  }

  @override
  Widget build(BuildContext context) {
    final activeProject = ref.watch(activeProjectProvider).valueOrNull;
    final isTooLarge = _estimatedTiles > 15000;

    return Dialog(
      backgroundColor: const Color(0xFF141F2C),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 680),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.lightBlueAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.download_for_offline, color: Colors.lightBlueAccent, size: 24),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Unduh Peta Offline',
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Format MBTiles Lokal (Offline-First)',
                          style: TextStyle(color: Colors.white60, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white60, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(color: Colors.white12, height: 24),

              // Nama Peta
              const Text(
                'NAMA BASEMAP OFFLINE',
                style: TextStyle(color: Colors.tealAccent, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameController,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFF0D141D),
                  hintText: 'Masukkan nama peta...',
                  hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Colors.white24)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Colors.lightBlueAccent)),
                ),
              ),
              const SizedBox(height: 14),

              // Sumber Tile
              const Text(
                'SUMBER TILE RASTER (APPROVED PROVIDER)',
                style: TextStyle(color: Colors.tealAccent, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D141D),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white24),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<DownloadableTileSource>(
                    value: _selectedSource,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF141F2C),
                    icon: const Icon(Icons.arrow_drop_down, color: Colors.white70),
                    items: TileSourceConfig.approvedSources.map((source) {
                      return DropdownMenuItem<DownloadableTileSource>(
                        value: source,
                        child: Text(
                          '${source.name} (${source.attribution})',
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (source) {
                      if (source != null) {
                        setState(() {
                          _selectedSource = source;
                          _recalculateEstimates();
                        });
                      }
                    },
                  ),
                ),
              ),
              if (_selectedSource.validateConfiguration() != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.vpn_key_off_outlined, color: Colors.orangeAccent, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedSource.validateConfiguration()!,
                          style: const TextStyle(color: Colors.orangeAccent, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // Zoom Range Slider
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'TINGKAT ZOOM (DETAIL)',
                    style: TextStyle(color: Colors.tealAccent, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                  ),
                  Text(
                    'Zoom ${_zoomRange.start.round()} - ${_zoomRange.end.round()}',
                    style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              RangeSlider(
                values: _zoomRange,
                min: 8,
                max: 18,
                divisions: 10,
                activeColor: Colors.lightBlueAccent,
                inactiveColor: Colors.white12,
                labels: RangeLabels(
                  'z${_zoomRange.start.round()}',
                  'z${_zoomRange.end.round()}',
                ),
                onChanged: (values) {
                  setState(() {
                    _zoomRange = values;
                    _recalculateEstimates();
                  });
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [
                  Text('z8 (Regional)', style: TextStyle(color: Colors.white38, fontSize: 10)),
                  Text('z14 (Desa/Jalan)', style: TextStyle(color: Colors.white38, fontSize: 10)),
                  Text('z18 (Blok/Pohon)', style: TextStyle(color: Colors.white38, fontSize: 10)),
                ],
              ),
              const SizedBox(height: 14),

              // Area & Bounds Info Box
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D141D),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.crop_free, color: Colors.tealAccent, size: 14),
                        const SizedBox(width: 6),
                        const Text(
                          'Cakupan Area Viewport:',
                          style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        Text(
                          '~${_areaHectares.toStringAsFixed(1)} Ha',
                          style: const TextStyle(color: Colors.tealAccent, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'BBOX: [${_bounds.southWest.latitude.toStringAsFixed(4)}, ${_bounds.southWest.longitude.toStringAsFixed(4)}] s/d [${_bounds.northEast.latitude.toStringAsFixed(4)}, ${_bounds.northEast.longitude.toStringAsFixed(4)}]',
                      style: const TextStyle(color: Colors.white38, fontSize: 10, fontFamily: 'monospace'),
                    ),
                    const Divider(color: Colors.white10, height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Column(
                          children: [
                            const Text('Estimasi Tile', style: TextStyle(color: Colors.white60, fontSize: 11)),
                            const SizedBox(height: 2),
                            Text(
                              '$_estimatedTiles',
                              style: TextStyle(
                                color: isTooLarge ? Colors.orangeAccent : Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        Container(width: 1, height: 28, color: Colors.white12),
                        Column(
                          children: [
                            const Text('Estimasi Storage', style: TextStyle(color: Colors.white60, fontSize: 11)),
                            const SizedBox(height: 2),
                            Text(
                              _estimatedSize,
                              style: TextStyle(
                                color: isTooLarge ? Colors.orangeAccent : Colors.lightBlueAccent,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        Container(width: 1, height: 28, color: Colors.white12),
                        Column(
                          children: [
                            const Text('Proyek Target', style: TextStyle(color: Colors.white60, fontSize: 11)),
                            const SizedBox(height: 2),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 80),
                              child: Text(
                                activeProject?.name ?? 'Default',
                                style: const TextStyle(color: Colors.tealAccent, fontSize: 12, fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (isTooLarge) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent, size: 16),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Jumlah tile cukup banyak (>15.000). Disarankan memperkecil rentang zoom atau area agar unduhan lebih cepat.',
                          style: TextStyle(color: Colors.orangeAccent, fontSize: 10.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 18),

              // Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Batal', style: TextStyle(color: Colors.white60)),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: _startDownload,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('Mulai Unduh', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _startDownload() {
    final validationError = _selectedSource.validateConfiguration();
    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validationError),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final name = _nameController.text.trim().isEmpty
        ? 'Peta_Offline_${DateTime.now().millisecondsSinceEpoch}'
        : _nameController.text.trim();

    ref.read(mapDownloadProvider.notifier).startDownload(
      name: name,
      source: _selectedSource,
      bounds: _bounds,
      minZoom: _zoomRange.start.round(),
      maxZoom: _zoomRange.end.round(),
    );

    Navigator.of(context).pop();

    // Immediately show the progress bottom sheet
    DownloadProgressSheet.show(context);
  }
}
