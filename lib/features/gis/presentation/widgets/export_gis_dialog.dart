import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/services/gis_export_service.dart';
import '../../domain/models/gis_feature.dart';
import '../../../projects/domain/providers/project_providers.dart';

class ExportGisDialog extends ConsumerStatefulWidget {
  final List<GisFeature>? selectedFeatures;
  final String? title;

  const ExportGisDialog({
    super.key,
    this.selectedFeatures,
    this.title,
  });

  static Future<void> show(
    BuildContext context, {
    List<GisFeature>? selectedFeatures,
    String? title,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => ExportGisDialog(
        selectedFeatures: selectedFeatures,
        title: title,
      ),
    );
  }

  @override
  ConsumerState<ExportGisDialog> createState() => _ExportGisDialogState();
}

class _ExportGisDialogState extends ConsumerState<ExportGisDialog> {
  GisExportFormat _selectedFormat = GisExportFormat.geojson;
  bool _isExporting = false;
  String? _errorMessage;

  @override
  Widget build(BuildContext context) {
    final activeProject = ref.watch(activeProjectProvider);
    final isSelectedMode = widget.selectedFeatures != null && widget.selectedFeatures!.isNotEmpty;
    final featureCount = isSelectedMode ? widget.selectedFeatures!.length : null;

    return AlertDialog(
      backgroundColor: const Color(0xFF101820),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.tealAccent, width: 1.2),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.teal.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.share_location, color: Colors.tealAccent, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title ?? (isSelectedMode ? 'EKSPOR FITUR TERPILIH' : 'EKSPOR DATA GIS PROYEK'),
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                ),
                Text(
                  isSelectedMode
                      ? '$featureCount fitur dipilih'
                      : (activeProject.valueOrNull?.name ?? 'Proyek Aktif'),
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Pilih format file ekspor:',
              style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...GisExportFormat.values.map((fmt) {
              final isSelected = _selectedFormat == fmt;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isSelected ? const Color(0xFF142834) : const Color(0xFF141F2C),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected ? Colors.tealAccent : Colors.white12,
                    width: isSelected ? 1.5 : 1.0,
                  ),
                ),
                // ignore: deprecated_member_use
                child: RadioListTile<GisExportFormat>(
                  dense: true,
                  value: fmt,
                  // ignore: deprecated_member_use
                  groupValue: _selectedFormat,
                  activeColor: Colors.tealAccent,
                  title: Text(
                    fmt.label,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white70,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      fontSize: 12.5,
                    ),
                  ),
                  subtitle: Text(
                    _getFormatSubtitle(fmt),
                    style: TextStyle(color: Colors.grey[400], fontSize: 10.5),
                  ),
                  // ignore: deprecated_member_use
                  onChanged: (val) {
                    if (val != null) setState(() => _selectedFormat = val);
                  },
                ),
              );
            }),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isExporting ? null : () => Navigator.pop(context),
          child: const Text('BATAL', style: TextStyle(color: Colors.grey)),
        ),
        ElevatedButton.icon(
          icon: _isExporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                )
              : const Icon(Icons.file_download, size: 18),
          label: Text(
            _isExporting ? 'MENGEKSPOR...' : 'BAGIKAN / SIMPAN',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.tealAccent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          ),
          onPressed: _isExporting ? null : _handleExport,
        ),
      ],
    );
  }

  String _getFormatSubtitle(GisExportFormat format) {
    switch (format) {
      case GisExportFormat.geojson:
        return 'Format standar GIS vektor & atribut dinamis lengkap';
      case GisExportFormat.kml:
        return 'Kompatibel dengan Google Earth & visualisasi 3D';
      case GisExportFormat.kmz:
        return 'Arsip kompresi KML dengan foto asli survei terlampir';
      case GisExportFormat.csv:
        return 'Tabel spreadsheet dengan WKT geometri & kolom atribut';
      case GisExportFormat.shapefile:
        return 'Dataset ESRI Shapefile (.shp, .shx, .dbf, .prj) dalam arsip ZIP';
      case GisExportFormat.geopackage:
        return 'Kontainer SQLite standar OGC GeoPackage (.gpkg)';
    }
  }

  Future<void> _handleExport() async {
    setState(() {
      _isExporting = true;
      _errorMessage = null;
    });

    try {
      final activeProjectId = ref.read(activeProjectIdProvider);
      final activeProject = ref.read(activeProjectProvider);
      final service = GisExportService();
      final projectName = activeProject.valueOrNull?.name;

      File exportedFile;
      if (widget.selectedFeatures != null && widget.selectedFeatures!.isNotEmpty) {
        exportedFile = await service.exportFeatures(
          features: widget.selectedFeatures!,
          projectId: activeProjectId,
          format: _selectedFormat,
          projectName: projectName,
        );
      } else {
        exportedFile = await service.exportProject(
          projectId: activeProjectId,
          format: _selectedFormat,
          projectName: projectName,
        );
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.teal.shade800,
            content: Text('File berhasil dibuat: ${exportedFile.path.split(Platform.pathSeparator).last}'),
            action: SnackBarAction(
              label: 'SHARE',
              textColor: Colors.tealAccent,
              onPressed: () {
                Share.shareXFiles(
                  [XFile(exportedFile.path, mimeType: _selectedFormat.mimeType)],
                  subject: 'Data GIS DigiMapper - ${projectName ?? activeProjectId}',
                );
              },
            ),
          ),
        );

        // Auto trigger native share sheet
        await Share.shareXFiles(
          [XFile(exportedFile.path, mimeType: _selectedFormat.mimeType)],
          subject: 'Data GIS DigiMapper - ${projectName ?? activeProjectId}',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isExporting = false;
          _errorMessage = 'Gagal mengekspor: $e';
        });
      }
    }
  }
}
