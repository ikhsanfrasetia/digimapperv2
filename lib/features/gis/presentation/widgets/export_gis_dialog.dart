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
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.0),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
              color: Color(0xFFDCFCE7),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.share_location, color: Color(0xFF059669), size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title ?? (isSelectedMode ? 'EKSPOR FITUR TERPILIH' : 'EKSPOR DATA GIS PROYEK'),
                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 14, fontWeight: FontWeight.bold),
                ),
                Text(
                  isSelectedMode
                      ? '$featureCount fitur dipilih'
                      : (activeProject.valueOrNull?.name ?? 'Proyek Aktif'),
                  style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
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
              style: TextStyle(color: Color(0xFF475569), fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...GisExportFormat.values.map((fmt) {
              final isSelected = _selectedFormat == fmt;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isSelected ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                    width: isSelected ? 1.5 : 1.0,
                  ),
                ),
                // ignore: deprecated_member_use
                child: RadioListTile<GisExportFormat>(
                  dense: true,
                  value: fmt,
                  // ignore: deprecated_member_use
                  groupValue: _selectedFormat,
                  activeColor: const Color(0xFF10B981),
                  title: Text(
                    fmt.label,
                    style: TextStyle(
                      color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF334155),
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                  subtitle: Text(
                    _getFormatSubtitle(fmt),
                    style: TextStyle(
                      color: isSelected ? const Color(0xFF047857) : const Color(0xFF64748B),
                      fontSize: 10.5,
                    ),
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
                style: const TextStyle(color: Color(0xFFEF4444), fontSize: 11),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isExporting ? null : () => Navigator.pop(context),
          child: const Text('BATAL', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
        ),
        ElevatedButton.icon(
          icon: _isExporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.file_download, size: 18),
          label: Text(
            _isExporting ? 'MENGEKSPOR...' : 'BAGIKAN / SIMPAN',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
          _errorMessage = e is StateError
              ? e.message.toString()
              : 'Gagal mengekspor: $e';
        });
      }
    }
  }
}
