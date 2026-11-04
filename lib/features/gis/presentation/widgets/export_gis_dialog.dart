import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/services/gis_export_service.dart';
import '../../domain/models/gis_feature.dart';
import '../../../tracking/domain/models/track.dart';
import '../../../projects/domain/providers/project_providers.dart';

class ExportGisDialog extends ConsumerStatefulWidget {
  final List<GisFeature>? selectedFeatures;

  /// Tracks to export together with [selectedFeatures] (filtered export).
  final List<Track>? selectedTracks;
  final String? title;

  const ExportGisDialog({
    super.key,
    this.selectedFeatures,
    this.selectedTracks,
    this.title,
  });

  static Future<void> show(
    BuildContext context, {
    List<GisFeature>? selectedFeatures,
    List<Track>? selectedTracks,
    String? title,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => ExportGisDialog(
        selectedFeatures: selectedFeatures,
        selectedTracks: selectedTracks,
        title: title,
      ),
    );
  }

  bool get _hasSelection =>
      (selectedFeatures?.isNotEmpty ?? false) || (selectedTracks?.isNotEmpty ?? false);

  int get _selectionCount => (selectedFeatures?.length ?? 0) + (selectedTracks?.length ?? 0);

  @override
  ConsumerState<ExportGisDialog> createState() => _ExportGisDialogState();
}

/// Which data a project export contains, by creation date.
enum _ExportPeriod { all, today, last7Days, custom }

class _ExportGisDialogState extends ConsumerState<ExportGisDialog> {
  GisExportFormat _selectedFormat = GisExportFormat.geojson;
  bool _isExporting = false;
  String? _errorMessage;

  _ExportPeriod _period = _ExportPeriod.all;
  DateTimeRange? _customRange;

  static final DateFormat _dateFormat = DateFormat('dd MMM yyyy');

  /// [start, end) window for the chosen period, or nulls for "all data".
  ({DateTime? from, DateTime? before}) get _window {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_period) {
      case _ExportPeriod.all:
        return (from: null, before: null);
      case _ExportPeriod.today:
        return (from: today, before: today.add(const Duration(days: 1)));
      case _ExportPeriod.last7Days:
        return (from: today.subtract(const Duration(days: 6)), before: today.add(const Duration(days: 1)));
      case _ExportPeriod.custom:
        final r = _customRange;
        if (r == null) return (from: null, before: null);
        final start = DateTime(r.start.year, r.start.month, r.start.day);
        final end = DateTime(r.end.year, r.end.month, r.end.day);
        return (from: start, before: end.add(const Duration(days: 1)));
    }
  }

  String get _periodDescription {
    final w = _window;
    if (w.from == null) return 'Semua data proyek akan diekspor.';
    final lastDay = w.before!.subtract(const Duration(days: 1));
    final from = _dateFormat.format(w.from!);
    final to = _dateFormat.format(lastDay);
    return from == to
        ? 'Data yang dibuat pada $from.'
        : 'Data yang dibuat $from – $to.';
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _customRange,
      helpText: 'Pilih rentang tanggal data',
      saveText: 'PILIH',
      builder: (ctx, child) => Theme(
        data: ThemeData.light().copyWith(
          colorScheme: const ColorScheme.light(
            primary: Color(0xFF10B981),
            onPrimary: Colors.white,
            onSurface: Color(0xFF0F172A),
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        _customRange = picked;
        _period = _ExportPeriod.custom;
        _errorMessage = null;
      });
    }
  }

  Widget _buildPeriodSelector() {
    Widget chip(String label, _ExportPeriod value, {VoidCallback? onTap}) {
      final selected = _period == value;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        labelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : const Color(0xFF334155),
        ),
        selectedColor: const Color(0xFF10B981),
        backgroundColor: const Color(0xFFF8FAFC),
        side: BorderSide(color: selected ? const Color(0xFF10B981) : const Color(0xFFE2E8F0)),
        visualDensity: VisualDensity.compact,
        onSelected: (_) {
          if (onTap != null) {
            onTap();
          } else {
            setState(() {
              _period = value;
              _errorMessage = null;
            });
          }
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Data yang diekspor:',
          style: TextStyle(color: Color(0xFF475569), fontSize: 12, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            chip('Semua', _ExportPeriod.all),
            chip('Hari ini', _ExportPeriod.today),
            chip('7 hari terakhir', _ExportPeriod.last7Days),
            chip(
              _period == _ExportPeriod.custom && _customRange != null ? 'Ubah tanggal…' : 'Pilih tanggal…',
              _ExportPeriod.custom,
              onTap: _pickCustomRange,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Icon(Icons.event_note, size: 14, color: Color(0xFF059669)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _periodDescription,
                style: const TextStyle(color: Color(0xFF047857), fontSize: 11),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeProject = ref.watch(activeProjectProvider);
    final isSelectedMode = widget._hasSelection;
    final featureCount = isSelectedMode ? widget._selectionCount : null;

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
            // Date filter applies to whole-project exports only; a manual
            // selection already defines exactly what is sent.
            if (!isSelectedMode) _buildPeriodSelector(),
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
      if (widget._hasSelection) {
        exportedFile = await service.exportFeatures(
          features: widget.selectedFeatures ?? const [],
          tracks: widget.selectedTracks ?? const [],
          projectId: activeProjectId,
          format: _selectedFormat,
          projectName: projectName,
        );
      } else {
        final window = _window;
        exportedFile = await service.exportProject(
          projectId: activeProjectId,
          format: _selectedFormat,
          projectName: projectName,
          createdFrom: window.from,
          createdBefore: window.before,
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
